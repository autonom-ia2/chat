require 'rails_helper'

# Este contato é (#2084/#2085): ler e gravar a relação do contato; ao tirar do funil, as sugestões de card que esperam
# uma pessoa expiram e, com "Arquivar", os cards abertos dele são arquivados.
RSpec.describe 'CRM contato relação API', type: :request do
  around { |example| with_modified_env(CRM_KANBAN_ENABLED: 'true') { example.run } }

  let(:account) { create_account_and_user.first }
  let(:admin) { account.users.first }
  let(:agent) { create_crm_agent(account: account).first }
  let(:inbox) { create_crm_inbox(account: account, members: [agent]) }
  let(:contact) { account.contacts.create!(name: 'Joana Lima', phone_number: '+5511987654321') }
  let(:conversation) { create_crm_conversation(account: account, inbox: inbox, contact: contact, assignee: agent) }
  let(:pipeline_and_stage) { create_crm_pipeline(account: account, user: admin, name: 'Comercial') }
  let(:url) { "/api/v1/accounts/#{account.id}/crm/contacts/#{contact.id}/relacao" }
  let!(:aberto) { card(:open) }

  before { account.enable_features!('contato_relacao') }

  def card(status)
    pipeline, stage = pipeline_and_stage
    created = account.crm_cards.create!(pipeline: pipeline, stage: stage, contact: contact, inbox: inbox,
                                        primary_conversation: conversation, title: "Pedido #{SecureRandom.hex(3)}")
    created.update!(status: status) unless status == :open
    created
  end

  def sugestao
    Crm::SubjectDecision.create!(account: account, conversation: conversation, mode: 'suggest', action: 'create',
                                 state: 'suggested', title: 'Seguro auto', pipeline: pipeline_and_stage.first)
  end

  def marcar(relacao, arquivar_cards: false, user: admin)
    put url, params: { relacao: relacao, arquivar_cards: arquivar_cards }, headers: auth_headers(user), as: :json
  end

  it 'com a flag desligada, a rota não existe' do
    account.disable_features!('contato_relacao')

    get url, headers: auth_headers(admin)
    expect(response).to have_http_status(:not_found)
    marcar('parceiro')
    expect(response).to have_http_status(:not_found)
    expect(contact.reload).to be_relacao_interessado
  end

  it 'lê a relação, os cards abertos e se a pessoa pode mudar' do
    card(:won)

    get url, headers: auth_headers(admin)

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq('relacao' => 'interessado', 'cardsAbertos' => 1, 'podeEditar' => true)
  end

  it 'tira do funil e arquiva o card aberto quando a pessoa escolhe Arquivar' do
    pendente = sugestao
    ganho = card(:won)

    marcar('parceiro', arquivar_cards: true)

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq('relacao' => 'parceiro', 'cardsArquivados' => 1, 'cardsNaoArquivados' => 0)
    expect(contact.reload).to be_relacao_parceiro
    expect(aberto.reload).to be_archived
    expect(ganho.reload).to be_won
    expect(pendente.reload.state).to eq('expired')
  end

  it 'com Deixar, o card continua aberto e a sugestão expira do mesmo jeito' do
    pendente = sugestao

    marcar('nao_e_negocio')

    expect(response.parsed_body).to eq('relacao' => 'nao_e_negocio', 'cardsArquivados' => 0, 'cardsNaoArquivados' => 0)
    expect(aberto.reload).to be_open
    expect(pendente.reload.state).to eq('expired')
  end

  it 'voltar para Interessado não mexe em sugestão nem em card' do
    contact.update!(relacao: :parceiro)
    pendente = sugestao

    marcar('interessado', arquivar_cards: true)

    expect(response.parsed_body).to include('relacao' => 'interessado', 'cardsArquivados' => 0)
    expect(aberto.reload).to be_open
    expect(pendente.reload.state).to eq('suggested')
  end

  it 'arquiva em lotes: contato com mais cards abertos que o lote não fica pela metade' do
    stub_const('Crm::Cards::BulkAction::MAX_IDS', 1)
    outro = card(:open)

    marcar('parceiro', arquivar_cards: true)

    expect(response.parsed_body).to include('cardsArquivados' => 2, 'cardsNaoArquivados' => 0)
    expect([aberto.reload, outro.reload]).to all(be_archived)
  end

  it 'avisa o painel Assuntos da conversa que tinha sugestão' do
    sugestao
    allow(Crm::Subjects::Notifier).to receive(:notify)

    marcar('parceiro')

    expect(Crm::Subjects::Notifier).to have_received(:notify).with(conversation).once
  end

  # #4085: antes pedia confirmação, e o cartão atrasava o resto do pedido.
  context 'when o Guia marca na hora' do
    let(:guia) { Autonomia::Guide::Contexto.new(account: account, user: admin) }

    before do
      pipeline, stage = pipeline_and_stage
      account.crm_inbox_settings.create!(inbox: inbox, crm_enabled: true, subject_ai_mode: :suggest)
      account.crm_pipeline_inboxes.create!(pipeline: pipeline, inbox: inbox, default_stage: stage, created_by: admin)
    end

    def marcar_pelo_guia(relacao, **extra)
      guia.executar('PUT crm/contacts/:contact_id/relacao',
                    { caminho: { contact_id: contact.id }, corpo: { relacao: relacao, arquivar_cards: true, **extra },
                      descricao: 'Marquei que Joana não é negócio.' })
    end

    def desfazer_pelo_guia = Autonomia::Guide::Desfazer.new(execucao: guia.execucao.reload, user: admin).perform

    it 'o desfazer dele devolve o contato, os cards e a sugestão que esperava', :aggregate_failures do
      pendente = sugestao
      expect(marcar_pelo_guia('nao_e_negocio').ok).to be(true)
      expect(contact.reload).to be_relacao_nao_e_negocio
      expect(aberto.reload).to be_archived
      expect(pendente.reload.state).to eq('expired')
      allow(Crm::Subjects::Notifier).to receive(:notify)

      desfazer_pelo_guia

      expect(contact.reload).to be_relacao_interessado
      expect(aberto.reload).to be_open
      expect(pendente.reload.state).to eq('suggested')
      expect(Crm::Subjects::Notifier).to have_received(:notify).with(conversation).once
    end

    it 'a sugestão continua encerrada quando o contato volta para fora do funil', :aggregate_failures do
      contact.update!(relacao: :parceiro, relacao_marcada_em: 1.day.ago)
      pendente = sugestao
      marcar_pelo_guia('nao_e_negocio')

      desfazer_pelo_guia

      expect(contact.reload).to be_relacao_parceiro
      expect(pendente.reload.state).to eq('expired')
    end

    it 'o Guia desfaz a marca e a pessoa desfaz o Guia: a sugestão se encerra de novo, e a tela ainda a devolve', :aggregate_failures do
      pendente = sugestao
      marcar('parceiro')
      marcar_pelo_guia('interessado', desfazer: true)
      expect(pendente.reload.state).to eq('suggested')

      desfazer_pelo_guia

      expect(contact.reload).to be_relacao_parceiro
      expect(pendente.reload.state).to eq('expired')

      put url, params: { relacao: 'interessado', desfazer: true }, headers: auth_headers(admin), as: :json
      expect(pendente.reload.state).to eq('suggested')
    end

    it 'com pessoa próxima desligada, a marca antiga vale como interessado, e a sugestão volta', :aggregate_failures do
      contact.update!(relacao: :proxima, relacao_marcada_em: 1.day.ago)
      pendente = sugestao
      marcar_pelo_guia('parceiro')
      expect(pendente.reload.state).to eq('expired')

      desfazer_pelo_guia

      expect(contact.reload).to be_relacao_proxima
      expect(pendente.reload.state).to eq('suggested')
    end
  end

  it 'recusa relação desconhecida sem mudar nada' do
    marcar('cliente')

    expect(response).to have_http_status(:unprocessable_entity)
    expect(contact.reload).to be_relacao_interessado
  end

  it 'não mexe em sugestão de conversa de outro contato' do
    outro = account.contacts.create!(name: 'Outro', phone_number: '+5511900000000')
    alheia = Crm::SubjectDecision.create!(account: account, conversation: create_crm_conversation(account: account, inbox: inbox, contact: outro),
                                          mode: 'suggest', action: 'create', state: 'suggested', pipeline: pipeline_and_stage.first)

    marcar('parceiro')

    expect(alheia.reload.state).to eq('suggested')
  end

  it 'guarda quando e quem marcou, também em Interessado (#4009)' do
    marcar('parceiro')
    expect(contact.reload).to have_attributes(relacao_marcada_por_id: admin.id, relacao_marcada_em: be_within(1.minute).of(Time.current))

    marcar('interessado', user: agent)
    expect(contact.reload).to have_attributes(relacao: 'interessado', relacao_marcada_por_id: agent.id)
  end

  it 'com a flag de pessoa próxima desligada, recusa a marca (#4009)' do
    marcar('proxima')
    expect(response).to have_http_status(:unprocessable_entity)
    expect(contact.reload).to have_attributes(relacao: 'interessado', relacao_marcada_em: nil)
  end

  it 'com a flag de pessoa próxima desligada depois da marca, o desfazer só desfaz a da própria pessoa (#4009)' do
    contact.update!(relacao: :proxima, relacao_marcada_em: 1.minute.ago, relacao_marcada_por_id: agent.id)
    put url, params: { relacao: 'interessado', desfazer: true }, headers: auth_headers(admin), as: :json
    expect(response.parsed_body).to include('relacao' => 'interessado', 'perguntar' => false)
    expect(contact.reload).to have_attributes(relacao: 'proxima', relacao_marcada_por_id: agent.id)

    put url, params: { relacao: 'interessado', desfazer: true }, headers: auth_headers(agent), as: :json
    expect(contact.reload).to have_attributes(relacao: 'interessado', relacao_marcada_em: nil, relacao_marcada_por_id: nil)
  end

  it 'desfazer que não é sim nem não é recusado, e a marca fica (#4009)' do
    marcar('parceiro')

    ['não', ['true']].each do |valor|
      put url, params: { relacao: 'interessado', desfazer: valor }, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:unprocessable_entity)
    end
    expect(contact.reload).to have_attributes(relacao: 'parceiro', relacao_marcada_por_id: admin.id)
  end

  # A sugestão só volta se ainda vale: a caixa sugere e o funil está ligado a ela.
  context 'when desfazer devolve as sugestões que a marca encerrou (#4063)' do
    let!(:setting) { account.crm_inbox_settings.create!(inbox: inbox, crm_enabled: true, subject_ai_mode: :suggest) }

    before do
      pipeline, stage = pipeline_and_stage
      account.crm_pipeline_inboxes.create!(pipeline: pipeline, inbox: inbox, default_stage: stage, created_by: admin)
    end

    def desfazer(user: admin, **extra)
      put url, params: { relacao: 'interessado', desfazer: true, **extra }, headers: auth_headers(user), as: :json
    end

    it 'devolve a sugestão, e ela volta à tela' do
      pendente = sugestao
      marcar('parceiro')
      expect(pendente.reload.state).to eq('expired')

      desfazer

      expect(pendente.reload.state).to eq('suggested')
      get "/api/v1/accounts/#{account.id}/crm/conversations/#{conversation.display_id}/cards", headers: auth_headers(admin)
      expect(response.parsed_body['suggestion']).to include('id' => pendente.id)
    end

    it 'devolve com a marca que a tela viu' do
      account.enable_features!('agente_sabe_quem_fala')
      pendente = sugestao
      marcar('proxima')

      desfazer(marca_vista: response.parsed_body['marcadaEm'])

      expect(response.parsed_body).not_to have_key('recusada')
      expect(pendente.reload.state).to eq('suggested')
    end

    it 'a hora da marca tem fração de segundo, e a sugestão volta do mesmo jeito', :aggregate_failures do
      pendente = sugestao
      travel_to(Time.current.change(nsec: 123_456_789), with_usec: true) do
        marcar('parceiro')
        expect(contact.reload.relacao_marcada_em.nsec).to eq(123_456_000)
        expect(pendente.reload.updated_at).to eq(contact.relacao_marcada_em)

        desfazer
      end

      expect(pendente.reload.state).to eq('suggested')
    end

    it 'duas esperando na mesma conversa: só a mais nova volta', :aggregate_failures do
      antiga = sugestao
      nova = sugestao
      marcar('parceiro')

      desfazer

      expect([antiga, nova].map { |decisao| decisao.reload.state }).to eq(%w[expired suggested])
    end

    it 'o segundo toque em desfazer não muda nada', :aggregate_failures do
      pendente = sugestao
      marcar('parceiro')
      desfazer
      pendente.reload.update!(state: 'dismissed')
      allow(Crm::Subjects::Notifier).to receive(:notify)

      desfazer

      expect(response).to have_http_status(:ok)
      expect(contact.reload).to have_attributes(relacao: 'interessado', relacao_marcada_em: nil)
      expect(pendente.reload.state).to eq('dismissed')
      expect(Crm::Subjects::Notifier).not_to have_received(:notify)
    end

    it 'avisa o painel Assuntos só das conversas em que algo voltou' do
      outra = create_crm_conversation(account: account, inbox: inbox, contact: contact, assignee: agent)
      sugestao
      marcar('parceiro')
      allow(Crm::Subjects::Notifier).to receive(:notify)

      desfazer

      expect(Crm::Subjects::Notifier).to have_received(:notify).with(conversation).once
      expect(Crm::Subjects::Notifier).not_to have_received(:notify).with(outra)
    end

    it 'volta a que a marca encerrou, e não a que já tinha vencido por outro motivo', :aggregate_failures do
      pendente = sugestao
      vencida = sugestao.tap { |decisao| decisao.update!(state: 'expired', updated_at: 1.minute.ago) }
      marcar('parceiro')

      desfazer

      expect([pendente, vencida].map { |decisao| decisao.reload.state }).to eq(%w[suggested expired])
    end

    it 'não mexe na sugestão que uma pessoa já tinha respondido', :aggregate_failures do
      respondidas = %w[accepted dismissed].map { |estado| sugestao.tap { |decisao| decisao.update!(state: estado) } }
      marcar('parceiro')

      desfazer

      expect(respondidas.map { |decisao| decisao.reload.state }).to eq(%w[accepted dismissed])
    end

    %w[suggested accepted dismissed expired].each do |estado|
      it "não devolve a que foi trocada por outra (#{estado})" do
        pendente = sugestao
        marcar('parceiro')
        nova = sugestao.tap { |decisao| decisao.update!(state: estado, updated_at: 1.minute.from_now) }

        desfazer

        expect(pendente.reload.state).to eq('expired')
        expect(nova.reload.state).to eq(estado)
      end
    end

    %w[kept doubt].each do |estado|
      it "a decisão mais nova que não sugeriu nada não impede a volta (#{estado})" do
        pendente = sugestao
        marcar('parceiro')
        sugestao.update!(action: 'none', state: estado, updated_at: 1.minute.from_now)

        desfazer

        expect(pendente.reload.state).to eq('suggested')
      end
    end

    it 'não devolve a que deixou de valer: a caixa parou de sugerir' do
      pendente = sugestao
      marcar('parceiro')
      setting.update!(subject_ai_mode: :off)

      desfazer

      expect(contact.reload).to be_relacao_interessado
      expect(pendente.reload.state).to eq('expired')
    end

    it 'dar nome a um card: volta, mas não se o funil saiu da caixa', :aggregate_failures do
      aberto.update!(title: contact.name)
      pendente = sugestao.tap { |decisao| decisao.update!(action: 'rename', card: aberto) }
      marcar('parceiro')
      desfazer
      expect(pendente.reload.state).to eq('suggested')

      marcar('parceiro')
      account.crm_pipeline_inboxes.where(inbox: inbox).destroy_all
      desfazer
      expect(pendente.reload.state).to eq('expired')
    end

    it 'não devolve o que uma marca anterior encerrou' do
      pendente = sugestao
      marcar('parceiro')
      marcar('nao_e_negocio')

      desfazer

      expect(contact.reload).to be_relacao_interessado
      expect(pendente.reload.state).to eq('expired')
    end

    it 'marca de outra pessoa: nada volta e ninguém é avisado', :aggregate_failures do
      pendente = sugestao
      marcar('parceiro', user: agent)
      allow(Crm::Subjects::Notifier).to receive(:notify)

      desfazer

      expect(contact.reload).to be_relacao_parceiro
      expect(pendente.reload.state).to eq('expired')
      expect(Crm::Subjects::Notifier).not_to have_received(:notify)
    end

    it 'tela velha: nada volta e ninguém é avisado', :aggregate_failures do
      pendente = sugestao
      marcar('parceiro')
      allow(Crm::Subjects::Notifier).to receive(:notify)

      desfazer(marca_vista: 1_700_000_000)

      expect(response.parsed_body).to include('relacao' => 'parceiro', 'recusada' => true)
      expect(pendente.reload.state).to eq('expired')
      expect(Crm::Subjects::Notifier).not_to have_received(:notify)
    end

    it 'não mexe em sugestão de conversa de outro contato, mesmo com a hora da marca' do
      marcar('parceiro')
      outro = account.contacts.create!(name: 'Outro', phone_number: '+5511900000000')
      alheia = Crm::SubjectDecision.create!(account: account, mode: 'suggest', action: 'create', state: 'expired',
                                            conversation: create_crm_conversation(account: account, inbox: inbox, contact: outro),
                                            pipeline: pipeline_and_stage.first, updated_at: contact.reload.relacao_marcada_em)

      desfazer

      expect(alheia.reload.state).to eq('expired')
    end
  end

  context 'with agente_sabe_quem_fala on (#4009)' do
    let(:lida) do
      { 'social_instagram_is_business_follow_user' => true, 'instagram_profile_read' => { 'inbox_id' => inbox.id, 'at' => 1.day.ago.to_i } }
    end

    around { |example| with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true') { example.run } }

    before do
      account.enable_features!('agente_sabe_quem_fala')
      Autonomia::Agents::Config.enable_for!(account)
    end

    def ler(user = admin)
      get url, headers: auth_headers(user)
      response.parsed_body
    end

    # As condições da pergunta: a conta segue a pessoa, a equipe já escreveu a ela e há um agente ligado na caixa.
    def com_motivo_para_perguntar
      contact.update!(additional_attributes: lida)
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, sender: agent, content: 'Vem sim!')
      agente = Autonomia::Agents::Agent.create!(account: account, name: 'Clara', agent_type: 'custom', status: :active, enabled: true,
                                                instruction: 'Atenda.')
      Autonomia::Agents::AgentInbox.create!(agent: agente, inbox: inbox, account: account, agent_bot: create(:agent_bot, account: account))
    end

    it 'marca, diz quem e quando, e o card criado à mão continua aberto' do
      marcar('proxima')

      expect(contact.reload).to be_relacao_proxima
      expect(response.parsed_body).to include('marcadaEm' => contact.relacao_marcada_em.to_i)
      expect(aberto.reload).to be_open
      expect(ler).to include('relacao' => 'proxima', 'marcadaPor' => { 'id' => admin.id, 'name' => admin.available_name },
                             'marcadaEm' => contact.relacao_marcada_em.to_i, 'perguntar' => false)
    end

    it 'quem marcou saiu da conta: a data fica, o nome não' do
      contact.update!(relacao: :proxima, relacao_marcada_em: 1.day.ago, relacao_marcada_por_id: create(:user).id)

      expect(ler).to include('marcadaPor' => nil, 'marcadaEm' => be_present)
    end

    it 'com a flag desligada depois da marca, a tela lê interessado, como antes' do
      contact.update!(relacao: :proxima)
      account.disable_features!('agente_sabe_quem_fala')

      expect(ler).to eq('relacao' => 'interessado', 'cardsAbertos' => 1, 'podeEditar' => true)
    end

    it 'pergunta uma vez: some com o "Não" e volta com o desfazer' do
      com_motivo_para_perguntar
      expect(ler['perguntar']).to be(true)

      marcar('interessado')
      expect(ler['perguntar']).to be(false)

      put url, params: { relacao: 'interessado', desfazer: true }, headers: auth_headers(admin), as: :json
      expect(response.parsed_body).to include('perguntar' => true, 'marcadaEm' => nil)
      expect(contact.reload).to have_attributes(relacao: 'interessado', relacao_marcada_em: nil, relacao_marcada_por_id: nil)
      expect(ler['perguntar']).to be(true)
    end

    it 'o desfazer não volta com a pergunta quando a conta deixou de seguir a pessoa' do
      com_motivo_para_perguntar
      marcar('proxima')
      contact.reload.update!(additional_attributes: lida.merge('social_instagram_is_business_follow_user' => false))

      put url, params: { relacao: 'interessado', desfazer: true }, headers: auth_headers(admin), as: :json
      expect(response.parsed_body).to include('relacao' => 'interessado', 'perguntar' => false)
    end

    it 'diz em quais caixas do contato um agente responde' do
      com_motivo_para_perguntar
      expect(ler['caixasComAgente']).to eq([inbox.id])

      allow(Autonomia::Agents::Operate).to receive(:parado_desde).and_return(1.day.ago)
      expect(ler['caixasComAgente']).to eq([])
      allow(Autonomia::Agents::Operate).to receive(:parado_desde).and_call_original

      agente = Autonomia::Agents::Agent.find_by!(account: account)
      agente.update!(config: { 'test_allowlist_phones' => ['+5511900000000'] })
      expect(ler['caixasComAgente']).to eq([])
      agente.update!(config: { 'test_allowlist_phones' => [contact.phone_number] })
      expect(ler['caixasComAgente']).to eq([inbox.id])

      agente.update!(enabled: false)
      expect(ler['caixasComAgente']).to eq([])
    end

    it 'a resposta de uma tela velha não passa por cima da marca que chegou antes', :aggregate_failures do
      marcar('proxima')
      marcada_em = contact.reload.relacao_marcada_em

      put url, params: { relacao: 'interessado', marca_vista: nil }, headers: auth_headers(admin), as: :json
      expect(response.parsed_body).to include('relacao' => 'proxima', 'recusada' => true, 'marcadaEm' => marcada_em.to_i)
      expect(contact.reload).to have_attributes(relacao: 'proxima', relacao_marcada_em: marcada_em)
    end

    it 'com ninguém marcado, a resposta com a marca que a tela viu é gravada', :aggregate_failures do
      put url, params: { relacao: 'proxima', marca_vista: nil }, headers: auth_headers(admin), as: :json

      expect(response.parsed_body).to include('relacao' => 'proxima')
      expect(response.parsed_body).not_to have_key('recusada')
      expect(contact.reload).to have_attributes(relacao: 'proxima', relacao_marcada_por_id: admin.id)
    end

    it 'marca vista que não é número inteiro nem nula é recusada, e nada é gravado', :aggregate_failures do
      [true, false, '', 'ontem', '5', '0x10', 5.9, ['5'], { a: 1 }].each do |valor|
        put url, params: { relacao: 'proxima', marca_vista: valor }, headers: auth_headers(admin), as: :json
        expect(response).to have_http_status(:unprocessable_entity)
      end
      expect(contact.reload).to have_attributes(relacao: 'interessado', relacao_marcada_em: nil)
    end

    it 'o desfazer só vale sobre a marca que a tela viu, mesmo entre duas abas da mesma pessoa', :aggregate_failures do
      contact.update!(relacao: :parceiro, relacao_marcada_em: Time.zone.at(1_800_000_000), relacao_marcada_por_id: admin.id)

      put url, params: { relacao: 'interessado', desfazer: true, marca_vista: 1_700_000_000 }, headers: auth_headers(admin), as: :json
      expect(response.parsed_body).to include('relacao' => 'parceiro', 'recusada' => true)
      expect(contact.reload).to be_relacao_parceiro

      put url, params: { relacao: 'interessado', desfazer: true, marca_vista: 1_800_000_000 }, headers: auth_headers(admin), as: :json
      expect(response.parsed_body).not_to have_key('recusada')
      expect(contact.reload).to have_attributes(relacao: 'interessado', relacao_marcada_em: nil)
    end

    it 'duas marcas no mesmo segundo são diferentes: o desfazer da primeira não apaga a segunda', :aggregate_failures do
      freeze_time do
        put url, params: { relacao: 'proxima' }, headers: auth_headers(admin), as: :json
        primeira = response.parsed_body['marcadaEm']
        put url, params: { relacao: 'parceiro' }, headers: auth_headers(admin), as: :json

        put url, params: { relacao: 'interessado', desfazer: true, marca_vista: primeira }, headers: auth_headers(admin), as: :json
        expect(response.parsed_body).to include('relacao' => 'parceiro', 'recusada' => true)
        expect(contact.reload).to be_relacao_parceiro
      end
    end

    it 'o desfazer não apaga a marca que outra pessoa pôs depois' do
      marcar('proxima')
      contact.update!(relacao_marcada_por_id: agent.id)

      put url, params: { relacao: 'interessado', desfazer: true }, headers: auth_headers(admin), as: :json
      expect(response.parsed_body).to include('relacao' => 'proxima', 'perguntar' => false)
      expect(contact.reload).to have_attributes(relacao: 'proxima', relacao_marcada_por_id: agent.id)
    end

    it 'não pergunta a quem não é administrador, nem quando não se sabe se a conta segue a pessoa' do
      com_motivo_para_perguntar
      expect(ler(agent)['perguntar']).to be(false)

      contact.update!(additional_attributes: lida.except('social_instagram_is_business_follow_user'))
      expect(ler['perguntar']).to be(false)
    end

    it 'não pergunta sem um agente ou a IA dos comentários atendendo' do
      com_motivo_para_perguntar
      Autonomia::Agents::Agent.find_by!(account: account).update!(status: :paused)

      expect(ler['perguntar']).to be(false)
    end

    it 'a relação vai no contato que a tela recebe, para o selo' do
      contact.update!(relacao: :proxima, relacao_marcada_em: Time.zone.at(1_800_000_000))

      expect(contact.push_event_data).to include(relacao: 'proxima', relacao_marcada_em: 1_800_000_000)
      account.disable_features!('agente_sabe_quem_fala')
      expect(Contact.find(contact.id).push_event_data.keys & %i[relacao relacao_marcada_em]).to be_empty
    end

    it 'a relação não vai no evento da mensagem, que em canal de API chega ao próprio contato' do
      contact.update!(relacao: :proxima)
      mensagem = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, sender: contact)

      expect(mensagem.push_event_data[:sender]).to include(id: contact.id)
      expect(mensagem.push_event_data[:sender].keys & %i[relacao relacao_marcada_em]).to be_empty
      expect(conversation.reload.push_event_data.dig(:meta, :sender)).to include(relacao: 'proxima')
    end
  end

  context 'with função personalizada sem contact_manage' do
    before do
      conversation
      role = create(:custom_role, account: account, permissions: %w[conversation_manage contact_view])
      agent.account_users.find_by(account: account).update!(custom_role: role)
    end

    it 'lê, mas não grava' do
      get url, headers: auth_headers(agent)
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['podeEditar']).to be(false)

      marcar('parceiro', arquivar_cards: true, user: agent)
      expect(response).to have_http_status(:unauthorized)
      expect(contact.reload).to be_relacao_interessado
      expect(aberto.reload).to be_open
    end
  end
end
