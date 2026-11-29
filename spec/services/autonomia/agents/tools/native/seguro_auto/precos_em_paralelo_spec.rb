require 'rails_helper'

# #3273: os preços dos planos em paralelo. Falha em VÁRIOS futuros (o 401 ou o 4xx batem em todos os planos) sobe como o
# erro do primeiro plano que falhou, nunca como `Concurrent::MultipleErrors`, que escapava do `FalhasDoAuto` (CI de
# c4b35eee59). Só WebMock (`JustosCotacaoAuto`).
RSpec.describe Autonomia::Agents::Tools::Native::SeguroAuto::PrecosEmParalelo do
  include JustosCotacaoAuto

  let(:erro) { Autonomia::Seguradoras::Justos::Cliente::Erro }
  let(:codigos) { Autonomia::Seguradoras::Justos::Codigos }
  let(:cliente) { Autonomia::Seguradoras::Justos::Cliente.new(broker_id: 'corretora-teste', cnpj: '00000000000000') }
  let(:pricing_url) { "#{JustosCotacaoAuto::API}/brokers/quote/#{JustosCotacaoAuto::QUOTE_ID}/pricing" }
  let(:prontos) do
    [{ 'chave' => 'roubo_e_furto', 'selecao' => { 'roubo-e-furto' => 'theft-total-loss' } },
     { 'chave' => 'terceiros', 'selecao' => { 'roubo-e-furto' => 'theft-total-loss', 'danos-materiais' => 'material-100k' } },
     { 'chave' => 'completo', 'selecao' => { 'roubo-e-furto' => 'theft-total-loss', 'incendio' => 'fire-partial-loss' } }]
  end
  let(:personalizado) { { 'chave' => 'personalizado', 'selecao' => { 'backup-car' => 'backup-car-30days' } } }

  around { |exemplo| no_ambiente_da_justos { exemplo.run } }

  before { stub_justos }

  def precos(planos = prontos)
    described_class.dos(cliente: cliente, quote_id: JustosCotacaoAuto::QUOTE_ID, planos: planos)
  end

  it 'todos respondem: cada plano com o preço anual, na mesma ordem' do
    resultado = precos

    expect(resultado.pluck('chave')).to eq(%w[roubo_e_furto terceiros completo])
    expect(resultado.map { |plano| plano.dig('precos', 'total') }).to all(eq('3454.08'))
  end

  it '4xx em vários planos prontos: sobe o Cliente::Erro do pedido inválido, não MultipleErrors' do
    stub_request(:post, pricing_url).to_return(status: 422, body: { 'message' => 'x' }.to_json)

    expect { precos }.to raise_error(erro) { |falha| expect(falha.codigo).to eq(codigos::PEDIDO_INVALIDO) }
  end

  it '401 em vários futuros: sobe INDISPONIVEL, não MultipleErrors' do
    stub_request(:post, pricing_url).to_return(status: 401)

    expect { precos }.to raise_error(erro) { |falha| expect(falha.codigo).to eq(codigos::INDISPONIVEL) }
  end

  it 'o personalizado recusado sai da lista; os prontos seguem' do
    stub_request(:post, pricing_url)
      .with { |requisicao| JSON.parse(requisicao.body).dig('coverages_selected', 'backup-car') == 'backup-car-30days' }
      .to_return(status: 422, body: { 'message' => 'x' }.to_json)

    expect(precos(prontos + [personalizado]).pluck('chave')).to eq(%w[roubo_e_furto terceiros completo])
  end

  it 'razão que não é Cliente::Erro, em vários futuros, sobe como veio (C9)' do
    allow(cliente).to receive(:precificar).and_raise(IOError, 'falha local')

    expect { precos }.to raise_error(IOError, 'falha local')
  end
end
