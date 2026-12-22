require 'rails_helper'

# #4039: a legenda convida a comentar para receber algo? Quem lê é a IA; aqui, o HTTP dela é simulado, e a régua com o modelo de verdade é a
# convite_da_legenda_eval_spec.rb.
RSpec.describe Crm::MetaAds::ComentariosIa::ConviteDaLegenda do
  around do |example|
    with_modified_env(CRM_KANBAN_ENABLED: 'true', CRM_AI_ENABLED: 'true') { example.run }
  end

  let(:account) { create(:account) }
  let(:url) { 'https://api.openai.com/v1/responses' }
  let(:feature) { 'meta_ads_comentarios_ia' }

  before do
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    account.enable_features!('meta_ads_comentarios_ia')
    allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
    create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account, settings: { 'api_key' => 'chave-de-teste' })
  end

  def openai_responde(texto)
    stub_request(:post, url).to_return(
      status: 200, headers: { 'Content-Type' => 'application/json' },
      body: { id: 'resp_1', output_text: texto, usage: { input_tokens: 300, output_tokens: 20 } }.to_json
    )
  end

  # O que cada lado da dúvida responde: [com o texto do convite, sem ele].
  def lados(legenda = 'Comente TIME e receba o e-book')
    [true, false].map do |na_duvida|
      described_class.new(account: account, legenda: legenda, feature: feature).convida?(na_duvida: na_duvida)
    end
  end

  it 'uma pergunta por legenda, com o uso contado; a legenda editada é outra pergunta', :aggregate_failures do
    pedido = openai_responde({ promises: true, certainty: 0.95 }.to_json)

    2.times { expect(lados).to eq([true, true]) }
    expect(pedido).to have_been_made.once
    expect(Crm::AiUsageEvent.where(account_id: account.id, feature: feature).count).to eq(1)

    openai_responde({ promises: false, certainty: 0.95 }.to_json)
    expect(lados('Esse é o nosso time 💙')).to eq([false, false])
    expect(a_request(:post, url)).to have_been_made.twice
  end

  it 'o convite escrito na arte: vai o que a foto mostra, mesmo sem legenda', :aggregate_failures do
    openai_responde({ promises: true, certainty: 0.95 }.to_json)
    foto = 'Arte com o texto: comente GUIA e receba o PDF.'

    expect(described_class.new(account: account, legenda: nil, foto: foto, feature: feature).convida?(na_duvida: false)).to be(true)
    expect(a_request(:post, url).with { |pedido| pedido.body.include?('comente GUIA') }).to have_been_made.once
  end

  it 'na tela, o prazo é menor: a pergunta do comentário vem depois, na mesma requisição', :aggregate_failures do
    cliente = instance_double(Crm::Ai::ResponsesClient, create: { text: { promises: true, certainty: 0.9 }.to_json })
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
    classificador = Crm::MetaAds::ComentariosIa::Classificador

    described_class.new(account: account, legenda: 'Comente TIME', feature: classificador::FEATURE_DA_TELA).resposta

    expect(cliente).to have_received(:create).with(hash_including(timeout: described_class::PRAZO_NA_TELA))
    expect(described_class::PRAZO_NA_TELA + classificador::PRAZO).to be < 15
  end

  it 'a resposta de uma conta não vale para outra' do
    openai_responde({ promises: true, certainty: 0.95 }.to_json)
    lados
    outra = described_class.new(account: create(:account), legenda: 'Comente TIME e receba o e-book', feature: feature)

    expect(outra.convida?(na_duvida: false)).to be(false)
  end

  it 'sem certeza, vale o lado de quem perguntou, e a resposta fica guardada', :aggregate_failures do
    pedido = openai_responde({ promises: false, certainty: 0.5 }.to_json)

    expect(lados).to eq([true, false])
    expect(pedido).to have_been_made.once
  end

  it 'a IA fora do ar ou fora do formato: vale o lado de quem perguntou, e nada fica guardado', :aggregate_failures do
    stub_request(:post, url).to_timeout
    expect(lados).to eq([true, false])
    expect(Crm::AiUsageEvent.where(account_id: account.id, feature: feature).count).to eq(2)

    ['{', '[]', { promises: 'sim', certainty: 0.9 }.to_json, { promises: true, certainty: 7 }.to_json].each do |texto|
      openai_responde(texto)
      expect(lados).to eq([true, false])
    end

    openai_responde({ promises: false, certainty: 0.9 }.to_json)
    expect(lados).to eq([false, false])
  end

  it 'sem legenda nem foto não há convite, e sem a chave da conta ou com o cuidado desligado nada vai à IA', :aggregate_failures do
    pedido = openai_responde({ promises: true, certainty: 0.9 }.to_json)

    expect(lados(' ')).to eq([false, false])
    account.disable_features!('meta_ads_comentarios_ia')
    expect(lados).to eq([true, false])
    account.enable_features!('meta_ads_comentarios_ia')
    Integrations::Hook.where(account: account).delete_all
    expect(lados).to eq([true, false])

    expect(pedido).not_to have_been_requested
  end
end
