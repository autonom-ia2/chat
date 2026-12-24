# #4010: a conta com a venda na conversa ligada, a caixa do Instagram e a dona. Quem usa cria a atendente e o cuidado.
RSpec.shared_context 'with a venda na conversa' do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:inbox) { create(:channel_instagram, account: account).inbox }
  let(:user) { create(:user, account: account, role: :administrator) }
  let(:dona) { user.account_users.find_by(account: account) }

  around do |example|
    with_modified_env(CRM_KANBAN_ENABLED: 'true', CRM_AI_ENABLED: 'true', AUTONOMIA_AGENTS_ENABLED: 'true') { example.run }
  end

  before do
    allow(Autonomia::Agents::Config).to receive(:enabled?).and_call_original
    allow(Autonomia::Agents::Config).to receive(:enabled?).with(account).and_return(true)
    allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
    create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account, settings: { 'api_key' => 'chave-de-teste' })
    account.enable_features!('meta_ads_comentarios_ia', Crm::MetaAds::ComentariosIa::Venda::FLAG)
  end

  def agente(nome, **atributos)
    Autonomia::Agents::Agent.create!({ account: account, name: nome, agent_type: 'custom', status: :active, enabled: true,
                                       instruction: 'Atenda bem.' }.merge(atributos))
  end

  def na_porta(agente, caixa: inbox)
    resultado = Autonomia::Agents::Operate::InboxConnector.new(agent: agente, inbox: caixa, ativar: true).perform(connect: true)
    raise resultado.error.to_s unless resultado.success?

    agente
  end

  # A conversa que nasceu do privado deste cuidado.
  def do_post(care, caixa: inbox)
    create(:conversation, account: account, inbox: caixa).tap { |conversation| origem!(conversation, 'care_id' => care.id) }
  end

  def origem!(conversation, dados)
    antes = conversation.additional_attributes.to_h['meta_ads_comment'] || { 'network' => 'instagram', 'private_reply' => true }
    conversation.update!(additional_attributes: { 'meta_ads_comment' => antes.merge(dados).compact })
  end

  def consultas(&)
    total = 0
    contar = ->(*, payload) { total += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name]) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(contar, 'sql.active_record', &)
    total
  end
end
