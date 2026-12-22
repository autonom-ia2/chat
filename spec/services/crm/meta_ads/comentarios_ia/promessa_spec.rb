require 'rails_helper'

# #4039: o aviso de quem desliga o privado num post que promete mandar algo. Quem lê a legenda é a IA; aqui, o HTTP dela é simulado, e a régua
# com o modelo de verdade é a convite_da_legenda_eval_spec.rb.
RSpec.describe Crm::MetaAds::ComentariosIa::Promessa do
  around do |example|
    with_modified_env(CRM_KANBAN_ENABLED: 'true', CRM_AI_ENABLED: 'true') { example.run }
  end

  let(:account) { create(:account) }
  let(:url) { 'https://api.openai.com/v1/responses' }
  let(:legenda) { 'Comente TIME e receba o e-book' }
  let(:fonte) do
    instance_double(Crm::MetaAds::ComentariosIa::Fonte, legenda: legenda, redes: { 'instagram' => { inbox_id: 1, post_id: '1790' } })
  end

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

  def promete?
    described_class.new(account: account, fonte: fonte).call
  end

  it 'a IA diz que promete: avisa, e a mesma legenda não é perguntada de novo', :aggregate_failures do
    openai_responde({ promises: true, certainty: 0.95 }.to_json)

    2.times { expect(promete?).to eq(promises: true) }

    expect(a_request(:post, url).with { |pedido| pedido.body.include?('Comente TIME') }).to have_been_made.once
    expect(Crm::AiUsageEvent.where(account_id: account.id, feature: 'meta_ads_comentarios_ia_tela').count).to eq(1)
  end

  it 'sem certeza, ou não prometendo, não avisa', :aggregate_failures do
    [[true, 0.5], [false, 0.99]].each do |promete, certeza|
      Rails.cache.clear
      openai_responde({ promises: promete, certainty: certeza }.to_json)
      expect(promete?).to eq(promises: false)
    end
  end

  it 'a IA fora do ar ou uma resposta quebrada não avisam nem ficam guardadas', :aggregate_failures do
    stub_request(:post, url).to_timeout
    expect(promete?).to eq(promises: false)
    openai_responde('{')
    expect(promete?).to eq(promises: false)
    openai_responde({ promises: true, certainty: 0.9 }.to_json)
    expect(promete?).to eq(promises: true)
  end

  it 'sem legenda, sem a chave da conta ou com o cuidado desligado na conta, não chama a IA', :aggregate_failures do
    pedido = openai_responde({ promises: true, certainty: 0.9 }.to_json)

    allow(fonte).to receive(:legenda).and_return(nil)
    expect(promete?).to eq(promises: false)
    allow(fonte).to receive(:legenda).and_return(legenda)
    account.disable_features!('meta_ads_comentarios_ia')
    expect(promete?).to eq(promises: false)
    account.enable_features!('meta_ads_comentarios_ia')
    Integrations::Hook.where(account: account).delete_all
    expect(promete?).to eq(promises: false)

    expect(pedido).not_to have_been_requested
  end
end
