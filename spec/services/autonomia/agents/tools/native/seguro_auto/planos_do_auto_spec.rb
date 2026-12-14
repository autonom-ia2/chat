require 'rails_helper'

# #3273 — as chaves dos planos e o que o modelo lê de cada um. A cotação real anonimizada traz em `plans[]` o `price`
# (mensal) e o `annual_price` (mensal × 12): nenhum dos dois pode virar preço.
RSpec.describe Autonomia::Agents::Tools::Native::SeguroAuto::PlanosDoAuto do
  let(:crua) { JSON.parse(file_fixture('justos/cotacao_v2.json').read) }
  let(:cotacao) { Autonomia::Seguradoras::Justos::Recortes.cotacao(crua) }
  let(:precos) do
    Autonomia::Agents::Tools::Native::SeguroAuto::Precos.de(
      Autonomia::Seguradoras::Justos::Recortes.preco_anual(JSON.parse(file_fixture('justos/pricing_completo.json').read))
    )
  end

  def codigo_do_erro
    yield
    nil
  rescue Autonomia::Seguradoras::Justos::Cliente::Erro => e
    e.codigo
  end

  it 'três planos com as chaves roubo_e_furto, terceiros e completo' do
    planos = described_class.prontos(cotacao)

    expect(planos.pluck('chave')).to eq(%w[roubo_e_furto terceiros completo])
    expect(planos.pluck('nome')).to eq(['Roubo e Furto', 'Roubo e Furto + Terceiros', 'Completo'])
    expect(planos.last['selecao']).to eq(crua['plans'].last['coverages_selected'])
  end

  it 'nunca lê price nem annual_price' do
    planos = described_class.prontos(crua)
    proibidos = crua['plans'].flat_map { |plano| [plano['price'], plano['annual_price']] }.compact.map(&:to_s)

    expect(planos.map(&:keys)).to all(eq(%w[chave nome selecao]))
    expect(proibidos).not_to be_empty
    expect(proibidos.none? { |valor| planos.to_json.include?(valor) }).to be(true)
  end

  it 'nome que a Justos ainda não usava vira plano_N pela posição' do
    resposta = { 'plans' => [{ 'name' => 'Completo', 'coverages_selected' => {} }, { 'name' => 'Novo', 'coverages_selected' => {} }] }

    expect(described_class.prontos(resposta).pluck('chave')).to eq(%w[completo plano_2])
  end

  it 'nome de plano desconhecido fica no log com o índice e o nome; o conhecido, não' do
    allow(Rails.logger).to receive(:warn)
    resposta = { 'plans' => [{ 'name' => 'Completo', 'coverages_selected' => {} }, { 'name' => 'Novo', 'coverages_selected' => {} }] }

    described_class.prontos(resposta)

    expect(Rails.logger).to have_received(:warn).with('[autonomia][seguro_auto] plano_pronto_desconhecido indice=1 nome=Novo').once
    expect(Rails.logger).not_to have_received(:warn).with(a_string_including('nome=Completo'))
  end

  it 'resumo ao modelo: preço do pricing em reais, faixas e rótulos, sem a seleção crua' do
    completo = described_class.prontos(cotacao).last.merge('precos' => precos)

    resumo = described_class.resumo([completo], cotacao['opcoes']).first

    expect(resumo.keys).to eq(%w[plano nome preco_anual a_vista parcelado coberturas])
    expect(resumo.values_at('plano', 'preco_anual', 'a_vista')).to eq(['completo', 'R$ 3.454,08', 'R$ 3.118,92'])
    expect(resumo['parcelado']).to eq([
                                        { 'de' => 1, 'ate' => 1, 'total' => 'R$ 3.118,92', 'parcela' => 'R$ 3.118,92' },
                                        { 'de' => 2, 'ate' => 4, 'total' => 'R$ 3.286,92', 'parcela' => 'R$ 821,73' },
                                        { 'de' => 5, 'ate' => 10, 'total' => 'R$ 3.454,08', 'parcela' => 'R$ 345,41' }
                                      ])
    expect(resumo['coberturas']).to include('Danos materiais R$ 100 mil', 'Carro reserva de 7 dias')
  end

  it 'plano sem precos: indisponivel, não KeyError' do
    completo = described_class.prontos(cotacao).last

    expect(codigo_do_erro { described_class.resumo([completo], cotacao['opcoes']) }).to eq('indisponivel')
  end

  it 'simulação entra como ajuste_N sem mudar a lista recebida' do
    planos = [{ 'chave' => 'completo' }].freeze

    novos, chave = described_class.com_ajuste(planos, { 'nome' => 'Completo' })

    expect(chave).to eq('ajuste_1')
    expect(novos).to eq([{ 'chave' => 'completo' }, { 'nome' => 'Completo', 'chave' => 'ajuste_1' }])
    expect(planos).to eq([{ 'chave' => 'completo' }])
  end

  it 'passando de 10 simulações a mais velha sai e o número não se repete' do
    planos = [{ 'chave' => 'completo' }]
    12.times { planos, = described_class.com_ajuste(planos, { 'nome' => 'Completo' }) }

    expect(planos.pluck('chave')).to eq(['completo'] + (3..12).map { |numero| "ajuste_#{numero}" })
  end

  it 'ajuste gravado não sai ao passar de 10' do
    planos = [{ 'chave' => 'completo' }]
    11.times { planos, = described_class.com_ajuste(planos, { 'nome' => 'Completo' }, preservar: 'ajuste_1') }

    expect(planos.pluck('chave')).to eq(%w[completo ajuste_1] + (3..11).map { |numero| "ajuste_#{numero}" })
  end
end
