require 'rails_helper'

# #4229 — quem cuida dos agentes por uma função personalizada vê se a conversa passa, mas só escolhe quem recebe quem também
# cuida da IA do CRM.
RSpec.describe 'Autonomia passagem, por função', type: :request do
  let(:account) { create(:account, internal_attributes: { 'autonomia_agents_enabled' => true }) }
  let(:admin) { create(:user, account: account, role: :administrator, email: 'admin@example.com') }
  let(:gestora) { create(:user, account: account, role: :agent, email: 'gestora@example.com') }
  let(:ana) { create_crm_agent(account: account, name: 'Ana Souza').first }
  let(:caixa) { create_crm_inbox(account: account, name: 'WhatsApp', members: [ana]) }
  let(:clara) { Autonomia::Agents::Agent.create!(account: account, name: 'Clara', agent_type: 'custom', status: :active, enabled: true) }
  let(:url) { "/api/v1/accounts/#{account.id}/autonomia/agents/#{clara.id}/passagem" }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', CRM_KANBAN_ENABLED: 'true', CRM_AI_ENABLED: 'true') { example.run }
  end

  before do
    account.enable_features!('agente_so_informa')
    allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
    create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account, settings: { 'api_key' => 'chave-de-teste' })
    Autonomia::Agents::Operate::InboxConnector.new(agent: clara, inbox: caixa).perform(connect: true)
    funil, etapa = create_crm_pipeline(account: account, user: admin)
    Crm::PipelineInbox.create!(account: account, pipeline: funil, inbox: caixa, default_stage: etapa, auto_create_card: true, created_by: admin)
  end

  def com_a_funcao(*chaves)
    gestora.account_users.find_by!(account: account).update!(custom_role: create(:custom_role, account: account, permissions: chaves))
    gestora.create_new_auth_token
  end

  it 'sem cuidar da IA do CRM, não escolhe' do
    headers = com_a_funcao('autonomia_view', 'autonomia_manage')

    get url, headers: headers, as: :json
    expect(response.parsed_body).to eq('passa' => false, 'pode_escolher' => false, 'quem' => nil, 'sem_aviso' => [])

    put url, params: { user_id: ana.id }, headers: headers, as: :json
    expect(response).to have_http_status(:unauthorized)
  end

  it 'cuidando da IA do CRM, escolhe entre quem já atende no canal' do
    headers = com_a_funcao('autonomia_view', 'autonomia_manage', 'crm_view', 'crm_manage_ai')

    get url, headers: headers, as: :json
    expect(response.parsed_body).to include('pode_escolher' => true, 'pessoas' => [{ 'id' => ana.id, 'name' => 'Ana Souza' }])

    put url, params: { user_id: gestora.id }, headers: headers, as: :json
    expect(response).to have_http_status(:not_found)

    put url, params: { user_id: ana.id }, headers: headers, as: :json
    expect(response.parsed_body).to include('passa' => true, 'quem' => { 'id' => ana.id, 'name' => 'Ana Souza' })
  end

  it 'cuidando dos funis, mas não da IA do CRM, também não escolhe na conta sem funil' do
    account.crm_pipeline_inboxes.destroy_all
    account.crm_pipelines.destroy_all
    headers = com_a_funcao('autonomia_view', 'autonomia_manage', 'crm_view', 'crm_manage_pipelines')

    put url, params: {}, headers: headers, as: :json

    expect(response).to have_http_status(:unauthorized)
    expect(account.crm_pipelines).to be_empty
  end
end
