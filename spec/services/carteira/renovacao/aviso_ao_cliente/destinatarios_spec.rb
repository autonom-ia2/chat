require 'rails_helper'

# #4143: quem recebe o lembrete da renovação hoje, e por que os outros não. Tudo fictício.
RSpec.describe Carteira::Renovacao::AvisoAoCliente::Destinatarios do
  # Meio-dia de uma quinta-feira em São Paulo: para a conta, hoje é 12/11/2026.
  let(:hoje) { Date.new(2026, 11, 12) }
  let(:account) { conta_com_carteira(reporting_timezone: 'America/Sao_Paulo') }
  let(:caixa) { caixa_do_celular(account) }
  let(:config) { ligar_lembrete(account, caixa: caixa) }
  let(:marina) { create(:contact, account: account, name: 'Marina Exemplo', phone_number: '+5511900000023') }

  before { travel_to(Time.utc(2026, 11, 12, 15)) }

  def seguro(dias, pessoa: marina, **campos)
    criar_apolice(pessoa, fim_vigencia: hoje + dias, created_at: 90.days.ago, **campos)
  end

  def outra_pessoa(numero, **campos)
    create(:contact, account: account, phone_number: "+55119000001#{numero}", **campos)
  end

  def vezes
    described_class.new(config.reload).call
  end

  def avisado(apolice, marco:, quando:, tipo: 'aviso_renovacao_enviado')
    apolice.eventos.create!(tipo: tipo, quando: quando, valores: { marco: marco, vigencia: apolice.fim_vigencia.iso8601 })
  end

  it 'chama nos 30, 15 e 7 dias, e nos dias seguintes se o do dia não saiu' do
    dias = { 31 => nil, 30 => 30, 16 => 30, 15 => 15, 8 => 15, 7 => 7, 1 => 7, 0 => nil, -1 => nil }

    achados = dias.keys.map.with_index(10) do |faltam, numero|
      apolice = seguro(faltam, pessoa: outra_pessoa(numero))
      vezes.find { |vez| vez.apolices.include?(apolice) }&.marco
    end

    expect(achados).to eq(dias.values)
  end

  it 'não manda atrasado: nem o que passou antes de ligar, nem o que passou antes de o seguro chegar' do
    config.update!(aviso_ligado_em: Time.current)
    seguro(20)
    no_dia = seguro(15, pessoa: outra_pessoa(10))
    seguro(12, pessoa: outra_pessoa(11), created_at: 1.day.ago)

    expect(vezes.flat_map(&:apolices)).to eq([no_dia])
  end

  it 'o mesmo momento não se repete, e o momento seguinte sai' do
    apolice = seguro(15)
    avisado(apolice, marco: 30, quando: 15.days.ago)
    antes = vezes.map(&:marco)
    avisado(apolice, marco: 15, quando: 2.hours.ago)

    expect([antes, vezes]).to eq([[15], []])
  end

  it 'o lembrete que saiu com atraso empurra o seguinte: nunca dois em poucos dias' do
    apolice = seguro(15)
    avisado(apolice, marco: 30, quando: 1.day.ago)

    expect(vezes).to be_empty
  end

  it 'para quando o cliente responde depois do lembrete, em qualquer conversa dele' do
    apolice = seguro(15)
    conversa = conversa_com(marina, create(:inbox, account: account), quando: 20.days.ago)
    avisado(apolice, marco: 30, quando: 15.days.ago)
    antes = vezes.size
    mensagem_do_cliente(conversa, quando: 14.days.ago)

    expect([antes, vezes.size]).to eq([1, 0])
  end

  it 'o lembrete que não chegou não conta: a mensagem do cliente sobre outro assunto não para os próximos' do
    apolice = seguro(15)
    avisado(apolice, marco: 30, quando: 15.days.ago, tipo: 'aviso_nao_saiu')
    conversa_com(marina, caixa, quando: 12.days.ago)

    expect(vezes.map(&:marco)).to eq([15])
  end

  it 'quem recebeu hoje fica para amanhã, mesmo que o seguro do lembrete já tenha renovado' do
    renovou = seguro(30)
    avisado(renovou, marco: 30, quando: 3.hours.ago)
    renovou.update!(renovado_em: 1.hour.ago)
    outro = seguro(15, tipo: 'vida')
    antes = vezes
    travel 1.day

    expect([antes, vezes.flat_map(&:apolices)]).to eq([[], [outro]])
  end

  it 'não chama o cancelado, o que renovou, o que não renovou nem o tirado do quadro' do
    %i[cancelado_em renovado_em nao_renovou_em renovacao_card_removido_em].each_with_index do |coluna, indice|
      seguro(30, pessoa: outra_pessoa(10 + indice), **{ coluna => 1.day.ago })
    end

    expect(vezes).to be_empty
  end

  it 'não chama quem pediu para não receber, quem está bloqueado e quem não tem telefone' do
    seguro(30, pessoa: outra_pessoa(10, opted_out_at: 1.day.ago))
    seguro(30, pessoa: outra_pessoa(11, blocked: true))
    seguro(30, pessoa: create(:contact, account: account, phone_number: nil))

    expect(vezes).to be_empty
  end

  it 'o seguro de outra corretora só entra com o lembrete aceito' do
    seguro(30, de_fora: true)
    aceito = seguro(30, pessoa: outra_pessoa(10), de_fora: true, lembrete_aceito_em: 40.days.ago)

    expect(vezes.flat_map(&:apolices)).to eq([aceito])
  end

  it 'o seguro que chegou a esta ficha só pelo e-mail fica de fora: pode ser de outra pessoa' do
    apolice = seguro(30)
    apolice.eventos.create!(tipo: 'chegou_planilha', quando: 90.days.ago, valores: { Carteira::SoPeloEmail::CHAVE => true })

    expect(vezes).to be_empty
  end

  it 'com a apólice nova já guardada e ninguém ligando as duas, não lembra; a de outro carro não impede' do
    seguro(30, bem: 'Onix')
    seguro(395, bem: 'Onix', inicio_vigencia: hoje + 30)
    outra = outra_pessoa(10)
    do_gol = seguro(30, pessoa: outra, bem: 'Gol')
    seguro(395, pessoa: outra, bem: 'Onix', inicio_vigencia: hoje + 30)

    expect(vezes.flat_map(&:apolices)).to eq([do_gol])
  end

  it 'os seguros do cliente que acabam no mesmo dia vão juntos; os de outro dia esperam a vez' do
    juntos = [seguro(7), seguro(7, tipo: 'vida')]
    seguro(15)

    expect(vezes.map(&:apolices)).to eq([juntos])
    juntos.each { |apolice| avisado(apolice, marco: 7, quando: 1.hour.ago) }
    expect(vezes).to be_empty
    travel 1.day
    config.update!(aviso_ligado_em: 60.days.ago)
    expect(vezes.sole).to have_attributes(marco: 15)
  end

  it 'conta os que entram no lembrete nesta semana, com a mesma régua de quem recebe' do
    [36, 30, 21, 7].each_with_index { |dias, indice| seguro(dias, pessoa: outra_pessoa(10 + indice)) }
    seguro(37, pessoa: outra_pessoa(20))
    seguro(29, pessoa: outra_pessoa(21))
    seguro(30, pessoa: outra_pessoa(22, opted_out_at: 1.day.ago))
    seguro(30, pessoa: create(:contact, account: account, phone_number: nil))
    avisado(seguro(15, pessoa: outra_pessoa(23)), marco: 15, quando: 1.hour.ago)

    expect(described_class.new(config).nesta_semana).to eq(4)
  end

  it 'não mistura contas' do
    outra = conta_com_carteira
    criar_apolice(create(:contact, account: outra, phone_number: '+5511900000199'), fim_vigencia: hoje + 30, created_at: 90.days.ago)

    expect(vezes).to be_empty
  end
end
