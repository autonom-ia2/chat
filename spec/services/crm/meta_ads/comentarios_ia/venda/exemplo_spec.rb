require 'rails_helper'

# #4010: "A conversa fica assim", escrita pela IA. Aqui, só respostas simuladas.
RSpec.describe Crm::MetaAds::ComentariosIa::Venda::Exemplo do
  include_context 'with a venda na conversa'

  let(:leitura) { Crm::MetaAds::ComentariosIa::Venda::LerOTexto }
  let(:excerpts) { [{ 'kind' => 'price', 'text' => 'R$ 497' }, { 'kind' => 'link', 'text' => 'exemplo.com/curso' }] }
  let(:texto) { 'Mentoria por R$ 497. exemplo.com/curso' }
  let(:pedidos) { [] }

  before do
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    quebrado = excerpts.any? { |trecho| trecho['kind'] == 'broken_link' }
    allow(leitura).to receive(:new).and_return(instance_double(leitura, call: leitura::Lido.new(excerpts: excerpts, broken_link: quebrado)))
  end

  def ia_escreve(*respostas)
    respostas = respostas.map do |pessoa, resposta|
      { status: 200, headers: { 'Content-Type' => 'application/json' },
        body: { id: 'r', output_text: { pessoa: pessoa, resposta: resposta }.to_json, usage: { input_tokens: 9, output_tokens: 9 } }.to_json }
    end
    stub_request(:post, 'https://api.openai.com/v1/responses')
      .with { |request| pedidos << JSON.parse(request.body) }.to_return(*respostas)
  end

  def exemplo = described_class.new(account: account, texto: texto).call

  it 'o preço e o link saem iguais aos dela, no modelo da atendente, e o mesmo texto não gasta outra ida', :aggregate_failures do
    ida = ia_escreve(['vou contratar alguém', 'Que bom! A mentoria sai por [1.preco.1]. Veja: [1.link.1]'])

    2.times do
      expect(exemplo).to eq(status: 'ready', person: 'vou contratar alguém', reply: 'Que bom! A mentoria sai por R$ 497. Veja: exemplo.com/curso',
                            broken_link: false)
    end
    expect(ida).to have_been_requested.once
    expect(pedidos.first).to include('model' => Autonomia::Agents::Config::ANSWERER_MODEL)
    expect(pedidos.first.to_json).not_to include('497')
  end

  it 'um preço inventado é recusado, e a IA escreve de novo; na segunda recusa, sem exemplo', :aggregate_failures do
    ida = ia_escreve(['quero', 'Sai por R$ 300'], ['quero', 'Sai por [1.preco.1]'])
    expect(exemplo).to include(status: 'ready', reply: 'Sai por R$ 497')

    Rails.cache.clear
    ia_escreve(['quero', 'Sai por R$ 300'])
    expect(exemplo).to eq(status: 'unavailable', broken_link: false)
    expect(ida).to have_been_requested.times(4)
  end

  it 'a IA fora do ar, ou a conta sem a chave dela: sem exemplo, e nada fica guardado', :aggregate_failures do
    stub_request(:post, 'https://api.openai.com/v1/responses').to_return(status: 500, body: '{}')
    expect(exemplo).to eq(status: 'unavailable', broken_link: false)

    ia_escreve(['quero', 'Sai por [1.preco.1]'])
    expect(exemplo).to include(status: 'ready')

    Rails.cache.clear
    Integrations::Hook.where(account: account).destroy_all
    expect(exemplo).to eq(status: 'unavailable', broken_link: false)
  end

  describe 'com o link que não abre' do
    let(:excerpts) { [{ 'kind' => 'price', 'text' => 'R$ 497' }, { 'kind' => 'broken_link', 'text' => 'exemplo.com/curso' }] }

    it 'o link não aparece no exemplo, e a tela sabe', :aggregate_failures do
      ia_escreve(['quero', 'Sai por [1.preco.1]. Quer que eu chame a equipe?'])

      expect(exemplo).to include(status: 'ready', broken_link: true)
      expect(pedidos.first.to_json).not_to include('exemplo.com')
    end
  end

  describe 'sem preço no texto' do
    let(:excerpts) { [] }
    let(:texto) { 'Mentoria de vendas' }

    it 'a pessoa pergunta o preço, e a atendente só diz que chama quando o aviso pode chegar', :aggregate_failures do
      quem = class_double(Crm::MetaAds::ComentariosIa::Venda::QuemRecebe).as_stubbed_const
      ia_escreve(['quanto custa?', 'Vou pedir o valor.'])

      { true => described_class::CHAMA, false => described_class::PEDE_O_NUMERO }.each do |alcanca, frase|
        allow(quem).to receive(:new).and_return(instance_double(Crm::MetaAds::ComentariosIa::Venda::QuemRecebe, alcanca?: alcanca))
        exemplo
        expect(pedidos.last.to_json).to include(described_class::SEM_PRECO, frase)
      end
    end
  end
end
