require 'rails_helper'

# #4229 — a tela do agente só diz que a conversa passa para alguém quando passa mesmo, e "Escolher quem recebe" completa o
# que falta (funil, caixa, passagem e pessoa) num pedido só.
RSpec.describe 'Autonomia passagem', type: :request do
  let(:account) { create(:account, locale: 'pt_BR', internal_attributes: { 'autonomia_agents_enabled' => true }) }
  let(:rita) do
    # A fábrica monta o e-mail com o display_name, e o espaço o deixa inválido.
    create(:user, account: account, role: :administrator, name: 'Rita Lopes', display_name: 'Rita Lopes', email: 'rita@example.com')
  end
  let(:ana) { create_crm_agent(account: account, name: 'Ana Souza').first }
  let(:whatsapp) { create_crm_inbox(account: account, name: 'WhatsApp', members: [rita, ana]) }
  let(:clara) { agente('Clara') }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', CRM_KANBAN_ENABLED: 'true', CRM_AI_ENABLED: 'true') { example.run }
  end

  before do
    account.enable_features!('agente_so_informa')
    allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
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

  def acesso!(user, caixa, funil = nil)
    acesso = Crm::InboxAgentAccess.create!(account: account, inbox: caixa, user: user, all_pipelines: false, only_own: funil.nil?)
    acesso.agent_pipelines.create!(account: account, pipeline: funil) if funil
  end

  def nova_conversa(caixa = whatsapp)
    create_crm_conversation(account: account, inbox: caixa, contact: create(:contact, account: account)).tap do |conversa|
      Crm::Conversations::CardSyncer.new(conversation: conversa).perform
    end
  end

  # Um agente da equipe na caixa, que cuida do `funil`.
  def da_equipe!(nome, caixa, funil)
    agente(nome).tap do |agent|
      espelho = create(:agent_bot, account: account, name: nome, outgoing_url: nil)
      Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: caixa, account: account, agent_bot: espelho, papel: 'area')
      Crm::InboxAiAgent.create!(account: account, inbox: caixa, pipeline: funil, agent: agent)
    end
  end

  def regra(funil) = Crm::Ai::Config.handoff_settings(funil.stages.order(:position).first, funil.reload)

  describe 'GET' do
    it 'conta sem funil: ninguém recebe, e a pessoa pode escolher ali mesmo' do
      expect(ler).to eq(
        'passa' => false, 'pode_escolher' => true, 'quem' => nil, 'sem_aviso' => [], 'equipe' => true, 'tambem' => [],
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

    it 'só parte dos canais passa: diz em qual falta, e quem já recebe continua escolhido' do
      funil!(whatsapp, handoff: { 'enabled' => true, 'pool_type' => 'user', 'pool_id' => ana.id })
      atende!(create_crm_inbox(account: account, name: 'Site', members: [rita]))

      expect(ler).to include('passa' => false, 'sem_aviso' => ['Site'], 'quem' => { 'id' => ana.id, 'name' => 'Ana Souza' })
    end

    it 'canal que falta, com a passagem ligada e a IA do funil desligada: quem já recebe no outro continua escolhido' do
      funil!(whatsapp, handoff: { 'enabled' => true, 'pool_type' => 'user', 'pool_id' => ana.id })
      site = create_crm_inbox(account: account, name: 'Site', members: [ana])
      atende!(site)
      funil!(site, nome: 'Site').update!(metadata: { 'ai' => { 'enabled' => false, 'handoff' => { 'enabled' => true } } })

      expect(ler).to include('sem_aviso' => ['Site'], 'quem' => { 'id' => ana.id, 'name' => 'Ana Souza' })
    end

    it 'não oferece quem saiu do canal e, pelo acesso de antes, não cuidaria do funil' do
      acesso!(ana, whatsapp, funil!(create_crm_inbox(account: account, name: 'Site'), nome: 'Outro'))
      whatsapp.inbox_members.find_by!(user: ana).destroy!
      loja = create_crm_inbox(account: account, name: 'Loja', members: [ana, rita])
      atende!(loja)
      [whatsapp, loja].each { |caixa| funil!(caixa, nome: caixa.name) }

      expect(ler['pessoas'].pluck('name')).to eq(['Rita Lopes'])
    end

    it 'sem funil ainda, oferece quem vai cuidar do que nascer: quem cuida de todos, e não quem só faz a triagem' do
      acesso = Crm::InboxAgentAccess.create!(account: account, inbox: whatsapp, user: ana, all_pipelines: true, triage: false)
      expect(ler['pessoas'].pluck('name')).to eq(['Ana Souza', 'Rita Lopes'])

      acesso.update!(all_pipelines: false, triage: true)
      expect(ler['pessoas'].pluck('name')).to eq(['Rita Lopes'])
      acesso.update!(all_pipelines: true, triage: false)
      expect(escolher(user_id: ana.id)).to include('passa' => true, 'quem' => { 'id' => ana.id, 'name' => 'Ana Souza' })
    end

    it 'não oferece quem está no canal e não cuida do funil' do
      acesso!(ana, whatsapp, funil!(create_crm_inbox(account: account, name: 'Site'), nome: 'Outro'))
      funil!(whatsapp, handoff: { 'enabled' => true })

      expect(ler['pessoas'].pluck('name')).to eq(['Rita Lopes'])
      escolher(user_id: ana.id)
      expect(response).to have_http_status(:not_found)
    end

    it 'com a IA de assunto em Automática, vale a primeira etapa, onde o card nasce' do
      funil = funil!(whatsapp, handoff: { 'enabled' => true })
      segunda = create_crm_stage(account: account, pipeline: funil, name: 'Proposta')
      funil.pipeline_inboxes.sole.update!(auto_create_card: false, default_stage: segunda)
      Crm::InboxSetting.create!(account: account, inbox: whatsapp, crm_enabled: true, auto_create_card: false, subject_ai_mode: :auto)
      expect(ler['passa']).to be(true)

      funil.stages.order(:position).first.update!(metadata: { 'ai_handoff' => { 'enabled' => false } })
      expect(ler['passa']).to be(false)
    end

    it 'o agente da equipe segue o funil de que ele cuida, e não o que cria o card do canal' do
      Autonomia::Agents::Fase2.ligar!(account)
      funil!(whatsapp, handoff: { 'enabled' => true, 'pool_type' => 'user', 'pool_id' => ana.id })
      Crm::InboxSetting.create!(account: account, inbox: whatsapp, crm_enabled: true, auto_create_card: true)
      suporte = funil!(whatsapp, nome: 'Suporte', handoff: { 'enabled' => false })
      leo = da_equipe!('Léo', whatsapp, suporte)
      expect(ler['passa']).to be(true)
      expect(ler(agent: leo)['passa']).to be(false)

      suporte.update!(metadata: { 'ai' => { 'enabled' => false } })
      expect(ler(agent: leo)['passa']).to be(false)

      put caminho(leo), params: { user_id: rita.id }, headers: rita.create_new_auth_token, as: :json
      expect(regra(suporte)).to include('enabled' => true, 'pool_id' => rita.id)
      expect(ler['quem']).to eq('id' => ana.id, 'name' => 'Ana Souza')
    end

    it 'agente de IA que recebe: aparece só enquanto recebe mesmo, e completa o canal que falta' do
      Autonomia::Agents::Fase2.ligar!(account)
      vendas = funil!(whatsapp)
      leo = da_equipe!('Léo', whatsapp, funil!(whatsapp, nome: 'Suporte'))
      vendas.update!(metadata: { 'ai' => { 'enabled' => true, 'handoff' => { 'enabled' => true, 'pool_type' => 'ai_agent', 'pool_id' => leo.id } } })
      expect(ler).to include('passa' => true, 'quem' => { 'name' => 'Léo' })

      site = create_crm_inbox(account: account, name: 'Site', members: [ana])
      atende!(site)
      do_site = funil!(site, nome: 'Site')
      expect(ler).to include('passa' => false, 'sem_aviso' => ['Site'], 'quem' => { 'name' => 'Léo' })
      expect(escolher(manter: true)['passa']).to be(true)
      expect([regra(vendas), regra(do_site)]).to all(include('pool_type' => 'ai_agent', 'pool_id' => leo.id))

      leo.update!(status: :paused)
      expect(ler).to include('passa' => true, 'quem' => nil)
    end

    it 'quem recebia e saiu da caixa não aparece mais: vai para alguém da equipe' do
      funil!(whatsapp, handoff: { 'enabled' => true, 'pool_type' => 'user', 'pool_id' => ana.id })
      whatsapp.inbox_members.find_by!(user: ana).destroy!

      expect(ler).to include('passa' => true, 'quem' => nil)
    end

    it 'conta em que o próprio agente entrega a conversa: passa, e não há o que escolher' do
      account.disable_features!('agente_so_informa')
      expect(ler).to eq('passa' => true, 'pode_escolher' => false, 'quem' => nil, 'sem_aviso' => [])

      whatsapp.inbox_members.destroy_all
      expect(ler['passa']).to be_nil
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

      expect(account.crm_cards.find_by(conversation_id: nova_conversa.id)).to have_attributes(pipeline_id: funil.id)
    end

    it 'a conversa chega a quem foi escolhido' do
      allow(OnlineStatusTracker).to receive(:get_available_users).and_return(rita.id.to_s => 'online', ana.id.to_s => 'online')
      escolher(user_id: ana.id)
      conversa = nova_conversa

      Crm::Entrega.new(conversation: conversa, motivo: 'ia_crm', origem: 'spec').call

      expect(conversa.reload.assignee).to eq(ana)
    end

    it 'não liga o canal a um funil que escreve sozinho ao cliente: cria um que só passa a conversa' do
      vendas = funil!(create_crm_inbox(account: account, name: 'Site'))
      vendas.update!(is_default: true, metadata: { 'ai' => { 'auto_followup' => { 'enabled' => true } } })

      expect(escolher).to include('passa' => true, 'tambem' => [])
      expect(whatsapp.crm_pipeline_inboxes.sole.pipeline).to have_attributes(name: 'Atendimento', is_default: false)
      expect(vendas.reload.metadata['ai']).not_to have_key('handoff')
    end

    describe 'no funil em que a conversa já cai' do
      let(:zap) { create_crm_whatsapp_api_inbox(account: account, members: [rita, ana]) }
      let(:leo) { agente('Léo') }
      let(:funil) { funil!(zap) }

      before { atende!(zap, leo) }

      def ajusta!(**ajustes)
        funil.update!(metadata: { 'ai' => ajustes.stringify_keys })
        automacao = account.crm_stage_automations.create!(pipeline: funil, stage: funil.stages.first, name: 'Boas-vindas', trigger_event: :on_enter)
        expect(automacao).to be_enabled
      end

      def escolher_no_leo
        put caminho(leo), params: { user_id: ana.id }, headers: rita.create_new_auth_token, as: :json
        expect(response.parsed_body).to include('passa' => true)
      end

      # O cliente pediu para voltarem a falar: o que a IA do CRM agenda no card.
      def retornos
        card = account.crm_cards.find_by!(conversation_id: nova_conversa(zap).id)
        pedido = { detected: true, confidence: 1.0, requested_at: 2.days.from_now.strftime('%Y-%m-%dT%H:%M'), requested_at_text: 'depois de amanhã' }
        Crm::FollowUps::CallbackScheduler.new(card: card, callback: pedido).perform
        card.follow_ups.pluck(:automation_mode)
      end

      %w[message both].each do |modo|
        it "religar a IA não faz o funil escrever sozinho ao cliente (retorno em #{modo})" do
          ajusta!(enabled: false, callback_mode: modo, auto_move_enabled: true)
          escolher_no_leo

          expect(funil.reload.metadata['ai']).to include('enabled' => true, 'callback_mode' => 'reminder', 'auto_move_enabled' => false)
          expect(retornos).to eq(['reminder_only'])
        end
      end

      it 'o pedido novo nasce na 1ª etapa, sem automação, até a conta ligar o movimento automático' do
        ajusta!(enabled: false)
        create_crm_stage(account: account, pipeline: funil, name: 'Agendar').update!(metadata: { 'ai_criteria' => 'O cliente quer marcar.' })
        funil.update!(counts_as_sale: false)
        expect(Crm::Subjects::Etapa.candidatas(funil).map(&:name)).to eq(['Agendar'])

        escolher_no_leo
        expect(Crm::Subjects::Etapa.candidatas(funil.reload)).to eq([])

        Crm::Ai::SettingsUpdater.new(pipeline: funil, params: { auto_move_enabled: true }).perform
        expect(Crm::Subjects::Etapa.candidatas(funil.reload).map(&:name)).to eq(['Agendar'])
      end

      it 'com a IA já ligada, o que a conta ajustou continua como estava' do
        ajusta!(enabled: true, callback_mode: 'message', auto_move_enabled: true)
        escolher_no_leo

        expect(funil.reload.metadata['ai']).to include('callback_mode' => 'message', 'auto_move_enabled' => true)
        expect(retornos).to eq(['auto_send_message'])
      end
    end

    it 'ninguém do canal pode mais receber: diz que não deu, sem mudar nada' do
      whatsapp.inbox_members.destroy_all

      escolher

      expect(response).to have_http_status(:unprocessable_entity)
      expect(account.crm_pipelines).to be_empty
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

    it 'avisa também o canal em que a IA de assunto leva a conversa para o mesmo funil' do
      funil = funil!(whatsapp)
      site = create_crm_inbox(account: account, name: 'Site')
      Crm::PipelineInbox.create!(account: account, pipeline: funil, inbox: site, auto_create_card: false, created_by: rita)
      expect(ler['tambem']).to eq([])

      Crm::InboxSetting.create!(account: account, inbox: site, crm_enabled: true, auto_create_card: false, subject_ai_mode: :auto)
      expect(ler['tambem']).to eq(['Site'])

      # Escolher religa a IA do funil: o Site passa a cair nele também.
      funil.update!(metadata: { 'ai' => { 'enabled' => false } })
      expect(ler['tambem']).to eq(['Site'])
    end

    it 'avisa também o canal em que outro agente da equipe cuida do mesmo funil' do
      Autonomia::Agents::Fase2.ligar!(account)
      funil = funil!(whatsapp)
      instagram = create_crm_inbox(account: account, name: 'Instagram')
      Crm::PipelineInbox.create!(account: account, pipeline: funil, inbox: instagram, auto_create_card: false, created_by: rita)
      Crm::InboxSetting.create!(account: account, inbox: instagram, crm_enabled: true, auto_create_card: false)
      expect(ler['tambem']).to eq([])

      bia = da_equipe!('Bia', instagram, funil)
      expect(ler['tambem']).to eq(['Instagram'])

      # Fora do canal, a linha dela fica gravada e não vale mais.
      bia.agent_inboxes.find_by!(inbox: instagram).update!(deleted_at: Time.current)
      expect(ler['tambem']).to eq([])
    end

    it 'funil sem etapa não passa a conversa, e escolher cria as etapas' do
      funil = funil!(whatsapp, handoff: { 'enabled' => true })
      funil.pipeline_inboxes.sole.update!(default_stage: nil)
      funil.stages.destroy_all
      expect(ler['passa']).to be(false)

      expect(escolher['passa']).to be(true)
      expect(funil.stages.count).to eq(4)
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

    # #4236
    describe 'as etapas adiante da entrada' do
      let(:desligada) { { 'enabled' => false, 'mode' => 'round_robin', 'trigger' => '', 'prefer_online' => true } }

      # As etapas do funil, da entrada até ganho e perdido, cada uma com a sua regra (nil: segue a do funil).
      def etapas!(funil, *regras)
        (1...regras.size).each { |ordem| create_crm_stage(account: account, pipeline: funil, name: "Etapa #{ordem}", position: ordem) }
        funil.stages.order(:position).to_a.zip(regras).map do |etapa, regra|
          etapa.tap { etapa.update!(metadata: { 'ai_criteria' => 'fica', 'ai_handoff' => regra }.compact) }
        end
      end

      def recebe_em(funil)
        funil.reload.stages.order(:position, :id).map { |etapa| Crm::Ai::Config.handoff_settings(etapa, funil).values_at(:enabled, :pool_id) }
      end

      it 'com a passagem do funil desligada, a escolha vale em todas, inclusive em ganho e perdido' do
        funil = funil!(whatsapp)
        etapas = etapas!(funil, desligada, desligada, desligada, desligada)
        etapas[2].update!(is_won_stage: true)
        etapas[3].update!(is_lost_stage: true)

        expect(escolher(user_id: ana.id)['passa']).to be(true)
        expect(recebe_em(funil)).to eq([[true, ana.id]] * 4)
        expect(etapas.map { |etapa| etapa.reload.metadata }).to all(eq('ai_criteria' => 'fica'))
      end

      it 'com o funil ligado e a entrada desligada, também' do
        funil = funil!(whatsapp, handoff: { 'enabled' => true })
        etapas!(funil, desligada, desligada, nil)

        escolher(user_id: ana.id)

        expect(recebe_em(funil)).to eq([[true, ana.id]] * 3)
      end

      it 'com a entrada ligada por regra própria e o funil desligado, também' do
        funil = funil!(whatsapp)
        etapas!(funil, { 'enabled' => true }, desligada, nil)

        escolher(user_id: ana.id)

        expect(recebe_em(funil)).to eq([[true, ana.id]] * 3)
      end

      it 'com a regra da entrada sem dizer se está ligada, também' do
        funil = funil!(whatsapp, handoff: { 'enabled' => true })
        etapas!(funil, { 'trigger' => 'Só aqui' }, nil)

        expect(escolher(user_id: ana.id)['passa']).to be(true)
        expect(recebe_em(funil)).to eq([[true, ana.id]] * 2)
      end

      it 'com a IA do funil desligada, também: ninguém recebia em etapa nenhuma' do
        funil = funil!(whatsapp, handoff: { 'enabled' => true })
        etapas!(funil, nil, desligada, nil)
        funil.update!(metadata: { 'ai' => { 'enabled' => false, 'handoff' => { 'enabled' => true } } })

        escolher(user_id: ana.id)

        expect(recebe_em(funil)).to eq([[true, ana.id]] * 3)
      end

      it 'a etapa que entrega para outra pessoa continua com ela' do
        funil = funil!(whatsapp)
        etapas!(funil, desligada, { 'enabled' => true, 'pool_type' => 'user', 'pool_id' => rita.id }, desligada)

        escolher(user_id: ana.id)

        expect(recebe_em(funil)).to eq([[true, ana.id], [true, rita.id], [true, ana.id]])
      end

      it 'se a passagem já valia, a etapa que a conta desligou continua desligada' do
        funil = funil!(whatsapp, handoff: { 'enabled' => true })
        etapas!(funil, nil, desligada, nil)

        expect(escolher(user_id: ana.id)['quem']).to include('id' => ana.id)
        expect(recebe_em(funil)).to match([[true, ana.id], [false, anything], [true, ana.id]])
      end
    end

    it 'recusa pessoa de outra conta, sem mudar nada' do
      escolher(user_id: create(:user, account: create(:account), email: 'de-fora@example.com').id)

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
