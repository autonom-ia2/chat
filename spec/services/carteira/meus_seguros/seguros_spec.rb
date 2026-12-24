require 'rails_helper'

# Quais seguros a página "Meus seguros" mostra (#4145), e o telefone da assistência. Os dados são fictícios.
RSpec.describe Carteira::MeusSeguros::Seguros, :aggregate_failures do
  let(:account) { conta_com_carteira }
  let(:marina) { create(:contact, account: account) }
  let(:hoje) { Carteira::Selo.hoje(account) }

  def na_tela
    seguros = described_class.new(marina)
    seguros.na_tela(seguros.da_ficha)
  end

  it 'mostra o que vale, o que vai valer e o que venceu há pouco, nesta ordem' do
    venceu = criar_apolice(marina, fim_vigencia: hoje - 5)
    vai_valer = criar_apolice(marina, inicio_vigencia: hoje + 10, fim_vigencia: hoje + 375)
    vale = criar_apolice(marina, inicio_vigencia: hoje - 10, fim_vigencia: hoje)
    criar_apolice(marina, fim_vigencia: hoje - 61)
    criar_apolice(marina, cancelado_em: 1.day.ago)

    expect(na_tela.map { |linha| linha.values_at(:id, :situacao) })
      .to eq([[vale.id, 'vale'], [vai_valer.id, 'vai_valer'], [venceu.id, 'venceu']])
  end

  it 'o que venceu e já foi trocado não aparece' do
    antiga = criar_apolice(marina, fim_vigencia: hoje - 5)
    nova = criar_apolice(marina, apolice_anterior_id: antiga.id)
    expect(na_tela.pluck(:id)).to eq([nova.id])
  end

  it 'o que ainda vale e já foi renovado diz isso, e a tela não pede para renovar de novo' do
    atual = criar_apolice(marina, fim_vigencia: hoje + 12)
    nova = criar_apolice(marina, inicio_vigencia: hoje + 12, fim_vigencia: hoje + 377, apolice_anterior_id: atual.id)
    marcada = criar_apolice(marina, fim_vigencia: hoje + 20, renovado_em: Time.current)
    expect(na_tela.to_h { |linha| linha.values_at(:id, :renovado) }).to eq(atual.id => true, marcada.id => true, nova.id => false)
  end

  it 'o PDF que a corretora ainda não conferiu não sai: pode ser de outra pessoa' do
    carro = guardar_pdf_na(criar_apolice(marina))
    seguros = described_class.new(marina)
    expect(seguros.com_pdf(seguros.da_ficha, carro.id)).to eq(carro)

    carro.reload.update!(Carteira::Coberturas.a_conferir(carro.pdf.blob_id, { 'caso' => 'outro' }))
    expect(na_tela.sole[:temPdf]).to be(false)
    expect(seguros.com_pdf(seguros.da_ficha, carro.id)).to be_nil
  end

  it 'não mostra o que chegou só pelo e-mail' do
    allow(Carteira::SoPeloEmail).to receive(:fora_dos, &:none)
    criar_apolice(marina)
    expect(na_tela).to be_empty
    expect(described_class.new(marina).vazio?).to be(true)
  end

  describe 'o telefone da assistência' do
    let(:carro) { guardar_pdf_na(criar_apolice(marina, tipo: 'auto')) }

    def telefones(*linhas)
      carro.reload.update!(coberturas: { 'linhas' => linhas }, coberturas_do_pdf: carro.pdf.blob_id)
      na_tela.sole[:assistencia]
    end

    def linha(nome, telefone, **mais) = { 'nome' => nome, 'contratada' => true, 'telefone' => telefone, **mais.stringify_keys }

    it 'é o da apólice, um por número com o nome de cada cobertura, e nenhum quando ela não diz' do
      carro
      expect(na_tela.sole[:assistencia]).to eq([])

      lidos = telefones(linha('Vidros', '0800 000 0012'), linha('Carro reserva', '0800 000 0099', contratada: false),
                        linha('Assistência 24 horas', '4004-0001/0800 000 0004'), linha('Chaveiro', '0800-000-0004'))
      expect(lidos.map { |item| item.values_at(:nome, :telefone) })
        .to eq([['Assistência 24 horas, Chaveiro', '0800 000 0004'], ['Vidros', '0800 000 0012'], ['Assistência 24 horas', '4004-0001']])
    end

    it 'não corta a lista de coberturas do mesmo número: a que falta pode ser a que a pessoa procura' do
      nomes = ['Vidros laterais', 'Para-brisa', 'Faróis', 'Lanternas', 'Retrovisores', 'Carro reserva', 'Chaveiro', 'Guincho']
      expect(telefones(*nomes.map { |nome| linha(nome, '0800 000 0004') }).sole[:nome]).to eq(nomes.join(', '))
    end

    it 'o principal é o que a leitura marcou, e não o que se chama assistência; sem a marca, nenhum é' do
      linhas = [linha('Assistência residencial', '0800 000 0011'), linha('Vidros', '0800 000 0012'), linha('Guincho', '0800 000 0004')]
      expect(telefones(*linhas).pluck(:principal)).to eq([false, false, false])

      linhas.last['socorro'] = true
      expect(telefones(*linhas).select { |item| item[:principal] }.pluck(:nome)).to eq(['Guincho'])
    end
  end
end
