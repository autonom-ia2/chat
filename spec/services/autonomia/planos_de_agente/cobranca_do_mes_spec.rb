require 'rails_helper'

# #3719 PR 5b (decisão 7) — a cobrança do mês do super admin. CAMINHO DO DINHEIRO: cada situação que entra ou fica de
# fora tem um exemplo, e o CSV sai no jeito do Brasil.
RSpec.describe Autonomia::PlanosDeAgente::CobrancaDoMes do
  let(:chave) { 'seguro_viagem_universal' }
  let(:dezembro) { described_class.new(Date.new(2026, 12, 1)) }
  let(:sao_paulo) { ActiveSupport::TimeZone['America/Sao_Paulo'] }

  def plano(conta, preco: 19_700, liberado: false)
    Autonomia::PlanoDeAgente.create!(account: conta, agente: chave, preco_mensal_centavos: preco, moeda: 'BRL', dias_gratis: 7,
                                     origem: 'contratacao', gratis_desde: Time.zone.local(2026, 11, 1), liberado: liberado)
  end

  # `quando`: a hora da gravação; o resto vai para a linha do registro (`de_onde`, `cobra_desde`, `atende_ate`, `preco`).
  def registro(conta, acao, quando:, **campos)
    preco = campos.delete(:preco) || 19_700
    travel_to(quando) do
      Autonomia::AceiteDeAgente.create!({ account: conta, plano: Autonomia::PlanoDeAgente.de(conta, chave) || plano(conta, preco: preco),
                                          agente: chave, acao: acao, de_onde: 'dias_gratis', preco_mensal_centavos: preco, moeda: 'BRL',
                                          user_name: 'Ana Souza', versao_aviso: 'v1:x', texto_aviso: 'texto' }.merge(campos))
    end
  end

  def aceitou(conta, cobra_desde, quando: sao_paulo.local(2026, 11, 20), **)
    registro(conta, Autonomia::AceiteDeAgente::ACEITOU, quando: quando, cobra_desde: cobra_desde, **)
  end

  def situacoes(cobranca = dezembro)
    cobranca.linhas.to_h { |linha| [linha.account.name, linha.situacao] }
  end

  it 'separa pagando, parada com o mês pago e nos dias grátis com aceite' do
    pagando = create(:account, name: 'Pagando')
    aceitou(pagando, Date.new(2026, 12, 5))
    parada = create(:account, name: 'Parada')
    aceitou(parada, Date.new(2026, 11, 10))
    registro(parada, Autonomia::AceiteDeAgente::PAROU, quando: sao_paulo.local(2026, 12, 2), de_onde: 'pagando',
                                                       atende_ate: Date.new(2026, 12, 9))
    gratis = create(:account, name: 'Grátis')
    aceitou(gratis, Date.new(2027, 1, 3))

    expect(situacoes).to eq('Grátis' => 'gratis_com_aceite', 'Pagando' => 'pagando', 'Parada' => 'parada')
    total = dezembro.totais[chave]
    expect(total).to have_attributes(a_cobrar_centavos: 19_700, a_cobrar_contas: 1)
    expect(total.sem_cobranca).to eq('parada' => 1, 'gratis_com_aceite' => 1)
  end

  it 'a parada cobra no mês quando o dia do ciclo vem antes do fim do que ela atende' do
    conta = create(:account, name: 'Parou depois de pagar dezembro')
    aceitou(conta, Date.new(2026, 11, 5), quando: sao_paulo.local(2026, 10, 30))
    registro(conta, Autonomia::AceiteDeAgente::PAROU, quando: sao_paulo.local(2026, 12, 20), de_onde: 'pagando',
                                                      atende_ate: Date.new(2027, 1, 4))

    linha = dezembro.linhas.sole
    expect(linha).to have_attributes(situacao: 'parada', dia_da_cobranca: Date.new(2026, 12, 5), a_cobrar_centavos: 19_700)
    expect(described_class.new(Date.new(2027, 1, 1)).linhas.sole).to have_attributes(situacao: 'parada', dia_da_cobranca: nil)
  end

  it 'desfazer a parada não apaga o ciclo que já corria: cobra no mês e segue pagando' do
    conta = create(:account, name: 'Parou e desfez')
    aceitou(conta, Date.new(2026, 11, 5), quando: sao_paulo.local(2026, 10, 30))
    registro(conta, Autonomia::AceiteDeAgente::PAROU, quando: sao_paulo.local(2026, 12, 10), de_onde: 'pagando',
                                                      atende_ate: Date.new(2027, 1, 4))
    aceitou(conta, Date.new(2027, 1, 5), quando: sao_paulo.local(2026, 12, 15), de_onde: 'desfazer')

    expect(dezembro.linhas.sole).to have_attributes(situacao: 'pagando', dia_da_cobranca: Date.new(2026, 12, 5),
                                                    a_cobrar_centavos: 19_700, cobra_desde: Date.new(2026, 11, 5))
    expect(described_class.new(Date.new(2027, 1, 1)).linhas.sole.dia_da_cobranca).to eq(Date.new(2027, 1, 5))
  end

  it 'o dia 31 cobra no último dia do mês curto' do
    aceitou(create(:account), Date.new(2026, 10, 31), quando: sao_paulo.local(2026, 10, 20))

    expect(described_class.new(Date.new(2026, 11, 1)).linhas.sole.dia_da_cobranca).to eq(Date.new(2026, 11, 30))
  end

  it 'deixa de fora quem não paga no mês' do
    aceitou(create(:account, name: 'Liberada'), Date.new(2026, 12, 1)).plano.update!(liberado: true)
    aceitou(create(:account, name: 'Preço zero'), Date.new(2026, 12, 1), preco: 0)
    nos_gratis = create(:account, name: 'Parou nos grátis')
    aceitou(nos_gratis, Date.new(2026, 12, 10))
    registro(nos_gratis, Autonomia::AceiteDeAgente::PAROU, quando: sao_paulo.local(2026, 12, 3), atende_ate: Date.new(2026, 12, 9))
    pausada = create(:account, name: 'Pausada')
    aceitou(pausada, Date.new(2026, 9, 1), quando: sao_paulo.local(2026, 8, 20))
    registro(pausada, Autonomia::AceiteDeAgente::PAROU, quando: sao_paulo.local(2026, 10, 5), de_onde: 'pagando',
                                                        atende_ate: Date.new(2026, 10, 31))

    expect(dezembro.linhas).to be_empty
  end

  it 'lê o registro até o fim do mês: o que foi gravado depois não muda o mês que passou' do
    conta = create(:account, name: 'Conta')
    aceitou(conta, Date.new(2026, 11, 10))
    registro(conta, Autonomia::AceiteDeAgente::PAROU, quando: sao_paulo.local(2027, 1, 2), de_onde: 'pagando',
                                                      atende_ate: Date.new(2027, 1, 9))

    expect(situacoes).to eq('Conta' => 'pagando')
  end

  it 'um mês sem aceite fica vazio' do
    aceitou(create(:account), Date.new(2026, 12, 5))

    expect(described_class.new(Date.new(2026, 10, 1)).linhas).to be_empty
  end

  it 'o mês vem do link; fora do formato, é o mês de hoje' do
    travel_to(sao_paulo.local(2026, 12, 12)) do
      expect(described_class.mes('2026-11')).to eq(Date.new(2026, 11, 1))
      expect(described_class.mes('abc')).to eq(Date.new(2026, 12, 1))
      expect(described_class.mes(nil)).to eq(Date.new(2026, 12, 1))
    end
  end

  it 'o CSV usa ";", vírgula nos centavos e o BOM' do
    aceitou(create(:account, name: 'Corretora Exemplo'), Date.new(2026, 12, 5))

    csv = dezembro.csv
    expect(csv).to start_with("\uFEFF")
    linhas = CSV.parse(csv.delete_prefix("\uFEFF"), col_sep: ';')
    expect(linhas.size).to eq(2)
    expect(linhas.last).to include('Corretora Exemplo', '197,00', '05/12/2026', 'Ana Souza')
    expect(linhas.last[linhas.first.index(I18n.t('super_admin.cobranca_do_mes.csv.a_cobrar_no_mes'))]).to eq('197,00')
  end

  it 'nome que começa como fórmula sai no CSV com um apóstrofo na frente' do
    conta = create(:account, name: '=HYPERLINK("http://x","y")')
    aceitou(conta, Date.new(2026, 12, 4), quando: sao_paulo.local(2026, 11, 28))

    expect(dezembro.csv).to include(%('=HYPERLINK))
  end

  # #3719 PR 3a: a Cotação bloqueada pelo super admin não cobra do dia do bloqueio em diante; o ciclo já vencido fica.
  describe 'o Agente de Cotação bloqueado' do
    let(:chave) { Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO }
    let(:conta) { create(:account, name: 'Corretora') }

    def bloquear(dia)
      Autonomia::Insurance::Config.bloquear!(conta, agora: sao_paulo.local(dia.year, dia.month, dia.day, 15))
    end

    it 'a conta pagante bloqueada não fica a cobrar no mês seguinte: aparece Bloqueada, sem valor' do
      aceitou(conta, Date.new(2026, 11, 5), quando: sao_paulo.local(2026, 10, 30))
      bloquear(Date.new(2026, 11, 20))

      linha = dezembro.linhas.sole
      expect(linha).to have_attributes(situacao: 'bloqueada', dia_da_cobranca: nil, a_cobrar_centavos: 0)
      expect(dezembro.totais[chave]).to have_attributes(a_cobrar_centavos: 0, a_cobrar_contas: 0,
                                                        sem_cobranca: { 'bloqueada' => 1 })
    end

    it 'o ciclo que venceu antes do bloqueio fica a cobrar; o mês seguinte aparece bloqueado' do
      aceitou(conta, Date.new(2026, 11, 5), quando: sao_paulo.local(2026, 10, 30))
      bloquear(Date.new(2026, 12, 10))

      expect(dezembro.linhas.sole).to have_attributes(situacao: 'pagando', dia_da_cobranca: Date.new(2026, 12, 5))
      expect(described_class.new(Date.new(2027, 1, 1)).linhas.sole).to have_attributes(situacao: 'bloqueada', dia_da_cobranca: nil)
    end

    it 'desbloqueada, volta a cobrar do desbloqueio em diante; o mês que caiu no bloqueio segue sem cobrança' do
      aceitou(conta, Date.new(2026, 11, 5), quando: sao_paulo.local(2026, 10, 30))
      bloquear(Date.new(2026, 11, 20))
      Autonomia::Insurance::Config.desbloquear!(conta, agora: sao_paulo.local(2027, 1, 3, 10))

      expect(dezembro.linhas.sole).to have_attributes(situacao: 'bloqueada', dia_da_cobranca: nil)
      janeiro = described_class.new(Date.new(2027, 1, 1))
      expect(janeiro.linhas.sole).to have_attributes(situacao: 'pagando', dia_da_cobranca: Date.new(2027, 1, 5))
    end

    it 'um bloqueio novo não apaga o anterior, e repetir bloquear ou desbloquear não muda as datas' do
      aceitou(conta, Date.new(2026, 11, 5), quando: sao_paulo.local(2026, 10, 30))
      bloquear(Date.new(2026, 11, 20))
      bloquear(Date.new(2026, 11, 25))
      Autonomia::Insurance::Config.desbloquear!(conta, agora: sao_paulo.local(2027, 1, 3, 10))
      Autonomia::Insurance::Config.desbloquear!(conta, agora: sao_paulo.local(2027, 1, 10, 10))
      bloquear(Date.new(2027, 2, 10))

      expect(Autonomia::Insurance::Config.periodos_bloqueados(conta)).to eq(
        [[sao_paulo.local(2026, 11, 20, 15), sao_paulo.local(2027, 1, 3, 10)], [sao_paulo.local(2027, 2, 10, 15), nil]]
      )
      expect(dezembro.linhas.sole).to have_attributes(situacao: 'bloqueada')
      expect(described_class.new(Date.new(2027, 1, 1)).linhas.sole).to have_attributes(situacao: 'pagando')
      expect(described_class.new(Date.new(2027, 2, 1)).linhas.sole).to have_attributes(situacao: 'pagando')
      expect(described_class.new(Date.new(2027, 3, 1)).linhas.sole).to have_attributes(situacao: 'bloqueada')
    end

    it 'a marca do super admin é a liberação: a conta liberada fica de fora' do
      aceitou(conta, Date.new(2026, 11, 5), quando: sao_paulo.local(2026, 10, 30))
      Autonomia::Insurance::Config.enable_for!(conta)

      expect(dezembro.linhas).to be_empty
    end
  end
end
