require 'rails_helper'

# #4229 — a tela do agente só diz que a conversa passa para alguém quando passa mesmo, e "Escolher quem recebe" completa o
# que falta (funil, caixa, passagem e pessoa) num pedido só.
RSpec.describe 'Autonomia passagem', type: :request do
  let(:account) { create(:account, locale: 'pt_BR', internal_attributes: { 'autonomia_agents_enabled' => true }) }
  let(:rita) { create(:user, account: account, role: :administrator, name: 'Rita Lopes') }
  let(:ana) { create_crm_agent(account: account, name: 'Ana Souza').first }
  let(:whatsapp) { create_crm_inbox(account: account, name: 'WhatsApp', members: [rita, ana]) }
  let(:clara) { agente('Clara') }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', CRM_KANBAN_ENABLED: 'true', CRM_AI_ENABLED: 'true') { example.run }
  end

  before do
    account.enable_features!('agente_so_informa')
    create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account, settings: { 'api_key' => 'chave-de-teste' })
    atende!(whatsapp)
  end

  def agente(nome, **attrs)
    Autonomia::Agents::Agent.create!({ account: account, name: nome, agent_type: 'custom', status: :active, enabled: true }.merge(attrs))
  end

  def atende!(caixa, agent = clara)
    expect(Autonomia::Agents::Operate::InboxConnector.new(agent: agent, inbox: caixa).perform(connect: true)).to be_success
  end

  def caminho(agent = clara) = "/api/v1/accounts/#{account.id}/autonomia/agents/#{agent.id}/passagem"

  def ler(user: rita, agent: clara)
    get caminho(agent), headers: user.create_new_auth_token, as: :json
    response.parsed_body
  end

  def escolher(user: rita, **params)
    put caminho, params: params, headers: user.create_new_auth_token, as: :json
    response.parsed_body
  end

  # Um funil que já cria card para a caixa.
  def funil!(caixa, nome: 'Vendas', handoff: nil)
    funil, etapa = create_crm_pipeline(account: account, user: rita, name: nome)
    funil.update!(metadata: { 'ai' => { 'enabled' => true, 'handoff' => handoff }.compact })
    Crm::PipelineInbox.create!(account: account, pipeline: funil, inbox: caixa, default_stage: etapa, auto_create_card: true, created_by: rita)
    funil
  end

  def regra(funil) = Crm::Ai::Config.handoff_settings(funil.stages.order(:position).first, funil.reload)

  describe 'GET' do
    it 'conta sem funil: ninguém recebe, e a pessoa pode escolher ali mesmo' do
      expect(ler).to eq(
        'passa' => false, 'pode_escolher' => true, 'quem' => nil, 'equipe' => true, 'tambem' => [],
        'pessoas' => [{ 'id' => ana.id, 'name' => 'Ana Souza' }, { 'id' => rita.id, 'name' => 'Rita Lopes' }]
      )
    end

    it 'passa quando o funil da caixa entrega para alguém dela' do
      funil!(whatsapp, handoff: { 'enabled' => true, 'pool_type' => 'user', 'pool_id' => ana.id })

      expect(ler).to include('passa' => true, 'quem' => { 'id' => ana.id, 'name' => 'Ana Souza' })
    end

    it 'não passa com a passagem desligada, com a IA do funil desligada ou sem ninguém na caixa' do
      funil = funil!(whatsapp, handoff: { 'enabled' => false })
      expect(ler['passa']).to be(false)

      funil.update!(metadata: { 'ai' => { 'enabled' => false, 'handoff' => { 'enabled' => true } } })
      expect(ler['passa']).to be(false)

      funil.update!(metadata: { 'ai' => { 'enabled' => true, 'handoff' => { 'enabled' => true } } })
      expect(ler['passa']).to be(true)

      whatsapp.inbox_members.destroy_all
      expect(ler).to include('passa' => false, 'equipe' => false)
    end

    it 'não passa quando um dos canais do agente fica de fora' do
      funil!(whatsapp, handoff: { 'enabled' => true })
      atende!(create_crm_inbox(account: account, name: 'Site', members: [ana]))

      expect(ler['passa']).to be(false)
    end

    it 'quem recebia e saiu da caixa não aparece mais: vai para alguém da equipe' do
      funil!(whatsapp, handoff: { 'enabled' => true, 'pool_type' => 'user', 'pool_id' => ana.id })
      whatsapp.inbox_members.find_by!(user: ana).destroy!

      expect(ler).to include('passa' => true, 'quem' => nil)
    end

    it 'conta em que o próprio agente entrega a conversa: passa, e não há o que escolher' do
      account.disable_features!('agente_so_informa')

      expect(ler).to eq('passa' => true, 'pode_escolher' => false, 'quem' => nil)
    end

    it 'não diz nada do agente sem canal, do que ajuda a equipe nem sem a IA do CRM' do
      expect(ler(agent: agente('Sem canal'))).to eq('passa' => nil, 'pode_escolher' => false)
      expect(ler(agent: agente('Copiloto', actuation: 'internal'))).to eq('passa' => nil, 'pode_escolher' => false)
      with_modified_env(CRM_AI_ENABLED: 'false') { expect(ler).to eq('passa' => nil, 'pode_escolher' => false) }
    end
  end

  describe 'PUT' do
    it 'conta sem funil: cria o funil de atendimento, liga a caixa e a passagem, e a conversa nova chega à pessoa' do
      expect(escolher).to include('passa' => true, 'quem' => nil)

      funil = account.crm_pipelines.sole
      expect(funil).to have_attributes(name: 'Atendimento', is_default: true)
      expect(funil.stages.order(:position).pluck(:name)).to eq(['Novo pedido', 'Em atendimento', 'Esperando o cliente', 'Resolvido'])
      expect(regra(funil)).to include('enabled' => true, 'pool_type' => 'inbox')
      expect(regra(funil)['trigger']).to include('falar com uma pessoa')

      conversa = create_crm_conversation(account: account, inbox: whatsapp, contact: create(:contact, account: account))
      Crm::Conversations::CardSyncer.new(conversation: conversa).perform
      expect(account.crm_cards.find_by(conversation_id: conversa.id)).to have_attributes(pipeline_id: funil.id)
    end

    it 'o funil criado não manda nada sozinho ao cliente' do
      escolher

      funil = account.crm_pipelines.sole
      expect(Crm::Ai::Config.service_reminders_settings(funil).slice(*Crm::Ai::Config::SERVICE_REMINDER_KINDS).values).to all(be(false))
      expect(Crm::Ai::Config.auto_followup_settings(funil)['enabled']).to be(false)
      expect(Crm::Ai::Config.pipeline_callback_enabled?(funil)).to be(false)
    end

    it 'escolhe uma pessoa e põe no canal quem ainda não atende nele' do
      site = create_crm_inbox(account: account, name: 'Site', members: [ana])
      atende!(site)

      expect(escolher(user_id: rita.id)).to include('passa' => true, 'quem' => { 'id' => rita.id, 'name' => 'Rita Lopes' })
      expect(site.reload.members).to include(ana, rita)
    end

    it 'canal sem ninguém: a pessoa escolhida entra nele' do
      whatsapp.inbox_members.destroy_all

      expect(escolher(user_id: rita.id)).to include('passa' => true, 'equipe' => true)
      expect(whatsapp.reload.members).to eq([rita])
    end

    it 'mantém o que já estava ajustado no funil e avisa os outros canais em que também vale' do
      funil = funil!(whatsapp, handoff: { 'enabled' => false, 'trigger' => 'O cliente quer desconto', 'handoff_mode' => 'r3_invite' })
      Crm::PipelineInbox.create!(account: account, pipeline: funil, inbox: create_crm_inbox(account: account, name: 'Instagram'),
                                 auto_create_card: true, created_by: rita)
      expect(ler['tambem']).to eq(['Instagram'])

      escolher(user_id: ana.id)

      expect(account.crm_pipelines.count).to eq(1)
      expect(regra(funil)).to include('enabled' => true, 'trigger' => 'O cliente quer desconto', 'handoff_mode' => 'r3_invite',
                                      'pool_type' => 'user', 'pool_id' => ana.id)
    end

    it 'a etapa de entrada com regra própria não deixa a escolha sem efeito' do
      funil = funil!(whatsapp, handoff: { 'enabled' => true })
      etapa = funil.stages.first
      etapa.update!(metadata: { 'ai_handoff' => { 'enabled' => false } })
      expect(ler['passa']).to be(false)
      expect(escolher(user_id: ana.id)).to include('passa' => true, 'quem' => { 'id' => ana.id, 'name' => 'Ana Souza' })

      etapa.reload.update!(metadata: { 'ai_handoff' => { 'enabled' => true, 'trigger' => 'Só nesta etapa' } })
      expect(escolher(user_id: rita.id)['quem']).to eq('id' => rita.id, 'name' => 'Rita Lopes')
      expect(regra(funil)['trigger']).to eq('Só nesta etapa')
    end

    it 'recusa pessoa de outra conta, sem mudar nada' do
      escolher(user_id: create(:user, account: create(:account)).id)

      expect(response).to have_http_status(:not_found)
      expect(account.crm_pipelines).to be_empty
    end

    it 'não alcança agente de outra conta' do
      outra = create(:account)
      alheio = Autonomia::Agents::Agent.create!(account: outra, name: 'Alheio', agent_type: 'custom')

      put caminho(alheio), headers: rita.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end
  end
end
