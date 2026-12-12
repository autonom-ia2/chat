require 'rails_helper'

RSpec.describe 'WAHA Calls API (#3502)', type: :request do
  let(:channel) do
    create(:channel_api, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true })
  end
  let(:inbox) { channel.inbox }
  let(:account) { channel.account }
  # O painel mostra o available_name (display_name primeiro); a factory sorteia um display_name.
  let(:agent) do
    create(:user, account: account, role: :agent, name: 'Marina Alves', display_name: 'Marina Alves', email: 'marina@example.com')
  end
  let(:colega) { create(:user, account: account, role: :agent, name: 'Ana Souza') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:call) do
    create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C1', status: 'ringing')
  end
  let(:motor) do
    instance_double(Waha::Ligacoes::Motor, aceitar: {}, recusar: {}, encerrar: {}, ligacao: nil, atende_ligacoes?: true,
                                           liga?: false, ligacao_pelo_ref: nil,
                                           endereco_do_audio: 'wss://motor/c2y/calls/audio?token=t')
  end
  let(:base) { "/api/v1/accounts/#{account.id}/waha_calls" }

  around { |example| with_modified_env(C2Y_CALLS_WS_SECRET: 'x' * 40) { example.run } }

  before do
    account.enable_features!('ligacoes_no_painel')
    create(:inbox_member, user: agent, inbox: inbox)
    create(:inbox_member, user: colega, inbox: inbox)
    allow(Waha::Ligacoes::Motor).to receive(:new).and_return(motor)
    allow(ActionCable.server).to receive(:broadcast)
  end

  it 'conta sem a flag ligacoes_no_painel: as rotas não existem' do
    account.disable_features!('ligacoes_no_painel')

    post "#{base}/#{call.id}/accept", headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:not_found)
    expect(motor).not_to have_received(:aceitar)
  end

  it 'atende e devolve o endereço do áudio; o segundo recebe 409 com quem atendeu' do
    post "#{base}/#{call.id}/accept", headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('audio_url' => 'wss://motor/c2y/calls/audio?token=t')

    post "#{base}/#{call.id}/accept", headers: colega.create_new_auth_token, as: :json

    expect(response).to have_http_status(:conflict)
    expect(response.parsed_body).to include('error' => 'already_accepted', 'accepted_by_agent_name' => 'Marina Alves')
  end

  it 'quem não tem acesso à caixa não atende a ligação dela' do
    de_fora = create(:user, account: account, role: :agent)

    post "#{base}/#{call.id}/accept", headers: de_fora.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unauthorized)
    expect(motor).not_to have_received(:aceitar)
  end

  it 'ligação de outra conta não existe aqui' do
    outra_conta = create(:account)
    outra_caixa = create(:channel_api, account: outra_conta, additional_attributes: { 'provider' => 'waha', 'session' => 's2' }).inbox
    de_la = create(:call, account: outra_conta, inbox: outra_caixa, provider: :waha, provider_call_id: 'C7', status: 'ringing',
                          conversation: create(:conversation, account: outra_conta, inbox: outra_caixa))

    post "#{base}/#{de_la.id}/accept", headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:not_found)
    expect(motor).not_to have_received(:aceitar)
  end

  it 'o motor não respondeu nem disse depois se atendeu: 422 com unknown_state' do
    allow(motor).to receive(:aceitar).and_raise(Waha::Client::Timeout.new('x'))
    allow(motor).to receive(:ligacao).and_raise(Waha::Client::Timeout.new('x'))

    post "#{base}/#{call.id}/accept", headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body).to eq('error' => 'unknown_state')
  end

  it 'devolve a ligação em curso de quem recarregou a página' do
    get "#{base}/ativa", headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:no_content)

    call.update!(status: 'in_progress', accepted_by_agent: agent, started_at: Time.current)
    get "#{base}/ativa", headers: agent.create_new_auth_token, as: :json

    expect(response.parsed_body).to include('id' => call.id, 'call_id' => 'C1', 'provider' => 'waha',
                                            'conversation_display_id' => conversation.display_id, 'direction' => 'inbound')
  end

  it 'quem abre a página com a ligação já tocando para ele recebe o toque, com a agente e a hora em que ela atende (#3530)' do
    get "#{base}/ativa", params: { tocando: 1 }, headers: agent.create_new_auth_token
    expect(response).to have_http_status(:no_content)

    call.update!(meta: call.meta.merge(Waha::Ligacoes::Ia::Decisao::PROMESSA => { 'nome' => 'Bia', 'ate' => 1_800_000_000 }))
    get "#{base}/ativa", params: { tocando: 1 }, headers: agent.create_new_auth_token

    expect(response.parsed_body).to include('id' => call.id, 'status' => 'ringing', 'agente' => 'Bia', 'agente_ate' => 1_800_000_000,
                                            'tocando_ha' => be_between(0, 5))
  end

  it 'quem não pode ver a conversa não recebe a ligação que toca, nem os dados do cliente' do
    call
    allow(ConversationPolicy).to receive(:new).and_return(instance_double(ConversationPolicy, show?: false))

    get "#{base}/ativa", params: { tocando: 1 }, headers: agent.create_new_auth_token

    expect(response).to have_http_status(:no_content)
  end

  it 'a ligação tocando com alguém da equipe na conversa, com o painel aberto, não toca para outro que abre a página' do
    call
    conversation.update!(assignee: colega)
    OnlineStatusTracker.update_presence(account.id, 'User', colega.id)

    get "#{base}/ativa", params: { tocando: 1 }, headers: agent.create_new_auth_token

    expect(response).to have_http_status(:no_content)
  end

  it 'a dona da conversa fora do painel: a ligação toca também para quem abre a página (#3601)' do
    call
    conversation.update!(assignee: colega)

    get "#{base}/ativa", params: { tocando: 1 }, headers: agent.create_new_auth_token

    expect(response.parsed_body).to include('id' => call.id, 'status' => 'ringing')
  end

  it 'quem só vê a caixa lê a chave sem poder mudar; mudar é de quem gerencia a caixa' do
    account.enable_features!('whatsapp_rich_native')
    get "#{base}/chave", params: { inbox_id: inbox.id }, headers: agent.create_new_auth_token, as: :json

    expect(response.parsed_body).to eq('disponivel' => true, 'motivo' => nil, 'ligada' => true, 'pode_mudar' => false,
                                       'liga' => false, 'limite_por_dia' => nil, 'feitas_hoje' => 0)

    patch "#{base}/chave", params: { inbox_id: inbox.id, ligada: false }, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unauthorized)
    expect(channel.reload.additional_attributes['c2y_calls']).to be(true)
  end

  it 'sem o WhatsApp completo na conta, a chave diz o motivo' do
    get "#{base}/chave", params: { inbox_id: inbox.id }, headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to include('disponivel' => false, 'motivo' => 'conta_sem_motor_proprio', 'pode_mudar' => true)
  end

  it 'liga a chave no motor e marca a caixa; recusa sem estragar nada' do
    account.enable_features!('whatsapp_rich_native')
    channel.update!(additional_attributes: channel.additional_attributes.except('c2y_calls'))
    client = instance_double(Waha::Client)
    allow(motor).to receive_messages(sessao: 's1', client: client)
    allow(client).to receive(:get_session).and_return(
      { 'status' => 'WORKING', 'config' => { 'proxy' => { 'server' => 'p' } } },
      { 'status' => 'WORKING', 'config' => { 'proxy' => { 'server' => 'p' }, 'c2yCalls' => { 'enabled' => true } } }
    )
    allow(client).to receive(:update_session)

    patch "#{base}/chave", params: { inbox_id: inbox.id, ligada: true }, headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to include('disponivel' => true, 'motivo' => nil, 'ligada' => true, 'pode_mudar' => true)
    expect(client).to have_received(:update_session)
      .with('s1', config: { 'proxy' => { 'server' => 'p' }, 'c2yCalls' => { 'enabled' => true } })
    expect(channel.reload.additional_attributes['c2y_calls']).to be(true)

    allow(client).to receive(:get_session).and_return({ 'status' => 'SCAN_QR_CODE', 'config' => {} })
    patch "#{base}/chave", params: { inbox_id: inbox.id, ligada: false }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(channel.reload.additional_attributes['c2y_calls']).to be(true)
  end

  # #3748 (D3): o número que já atende ligações por outra caixa da conta volta 409; com `trocar`, a outra larga.
  it 'o número de outra caixa volta 409 com ela; trocar passa as ligações para esta' do
    account.enable_features!('whatsapp_rich_native')
    channel.update!(additional_attributes: channel.additional_attributes.except('c2y_calls'))
    outra = create(:channel_api, account: account, webhook_url: 'https://waha.example/webhooks/chatwoot/def',
                                 additional_attributes: { 'provider' => 'waha', 'session' => '5511987650001', 'c2y_calls' => true })
    client = instance_double(Waha::Client, update_session: {})
    allow(motor).to receive_messages(sessao: 's1', client: client)
    allow(client).to receive(:get_session).and_return(
      { 'status' => 'WORKING', 'me' => { 'id' => '5511987650001@c.us' }, 'config' => { 'c2yCalls' => { 'enabled' => true } } }
    )

    patch "#{base}/chave", params: { inbox_id: inbox.id, ligada: true }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:conflict)
    expect(response.parsed_body).to eq('error' => 'numero_ja_atendido', 'caixa' => { 'id' => outra.inbox.id, 'nome' => outra.inbox.name },
                                       'pode_trocar' => true)
    expect(channel.reload.additional_attributes).not_to have_key('c2y_calls')

    patch "#{base}/chave", params: { inbox_id: inbox.id, ligada: true, trocar: true }, headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to include('ligada' => true)
    expect(outra.reload.additional_attributes['c2y_calls']).to be(false)
    expect(channel.reload.additional_attributes).to include('c2y_calls' => true, 'c2y_calls_numero' => '551187650001')
  end

  describe '"Deixar com Bia" (#3530)' do
    it 'pede à agente de IA da conversa que atenda já' do
      bia = instance_double(Autonomia::Agents::Agent, id: 99)
      decisao = instance_double(Waha::Ligacoes::Ia::Decisao, quem_atende: bia, pode_prometer?: true)
      allow(Waha::Ligacoes::Ia::Decisao).to receive(:new).and_return(decisao)

      expect do
        post "#{base}/#{call.id}/agente", headers: agent.create_new_auth_token, as: :json
      end.to have_enqueued_job(Waha::Ligacoes::AgenteAtendeJob).with(call.id, 99, agora: true)
      expect(response).to have_http_status(:accepted)
    end

    it 'sem agente que atenda, responde 422 e a ligação segue tocando' do
      decisao = instance_double(Waha::Ligacoes::Ia::Decisao, quem_atende: nil, pode_prometer?: true)
      allow(Waha::Ligacoes::Ia::Decisao).to receive(:new).and_return(decisao)

      post "#{base}/#{call.id}/agente", headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(call.reload.status).to eq('ringing')
    end
  end

  describe '"Vou atender no celular" (#3606, E1)' do
    it 'segura a agente e devolve a hora em que ela atende' do
      freeze_time do
        post "#{base}/#{call.id}/segurar_agente", headers: agent.create_new_auth_token, as: :json

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body).to eq('agente_ate' => Time.zone.now.to_i + Waha::Ligacoes::Ia::Decisao::SEGURA_POR)
      end
    end

    it 'a ligação que parou de tocar responde 409' do
      call.update!(status: 'no_answer')

      post "#{base}/#{call.id}/segurar_agente", headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:conflict)
    end
  end

  # #3530: a agente de IA não pôde atender; quem está na conversa avisa quem administra a conta.
  describe '"Avisar o administrador" (#3530)' do
    # Como o conector grava a linha: escrita interna, senão o ContractGuard tira o waha_call_summary na criação.
    let(:bia) { criar_principal(account, nome: 'Bia') }
    let(:linha) do
      resumo = { 'call_id' => 'C1', 'outcome' => 'missed', 'is_video' => false, 'at' => 1,
                 'ia_nao_atendeu' => { 'nome' => 'Bia', 'motivo' => 'sem_credito', 'agente_id' => bia.id } }
      mensagem = build(:message, account: account, inbox: inbox, conversation: conversation, message_type: :activity,
                                 content: 'Ligação', content_attributes: { 'waha_call_summary' => resumo })
      Waha::RichNative::InternalWrite.mark!(mensagem).save!
      mensagem
    end
    let(:avisos) { Notification.where(notification_type: 'ia_da_conta', primary_actor: bia) }

    before do
      admin
      call.update!(message: linha)
    end

    it 'o primeiro toque avisa os administradores da conta, com quem pediu' do
      post "#{base}/#{call.id}/avisar_admin", headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq('avisado' => true)
      expect(avisos.pluck(:user_id)).to eq([admin.id])
      expect(avisos.first.secondary_actor).to eq(agent)
      expect(call.reload.meta[Waha::Ligacoes::AvisoAoAdmin::MARCA]).to be_present
      expect(call.push_event_data).to include(admin_avisado: true)
    end

    it 'o aviso diz quem parou e por quê, e leva à página da agente (não "um cliente precisa de um humano")' do
      post "#{base}/#{call.id}/avisar_admin", headers: agent.create_new_auth_token, as: :json

      aviso = avisos.first
      expect(aviso.meta).to include('estado' => 'sem_credito', 'origem' => 'ligacao', 'agente_id' => bia.id)
      expect(aviso.push_message_title).to eq('Bia stopped answering calls')
      expect(aviso.push_message_body).to eq("The AI credit ran out. Tap to open Bia's page and add credit.")
    end

    it 'o segundo toque, de quem for, responde o mesmo sem avisar de novo' do
      post "#{base}/#{call.id}/avisar_admin", headers: agent.create_new_auth_token, as: :json
      post "#{base}/#{call.id}/avisar_admin", headers: colega.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq('avisado' => true)
      expect(avisos.count).to eq(1)
    end

    it 'quem não participa da conversa é recusado e ninguém é avisado' do
      de_fora = create(:user, account: account, role: :agent)

      post "#{base}/#{call.id}/avisar_admin", headers: de_fora.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(avisos.count).to eq(0)
      expect(call.reload.meta[Waha::Ligacoes::AvisoAoAdmin::MARCA]).to be_nil
    end

    it 'na ligação em que a agente não ficou parada, não há o que avisar' do
      linha.update!(content_attributes: { 'waha_call_summary' => { 'call_id' => 'C1', 'outcome' => 'missed', 'is_video' => false, 'at' => 1 } })

      post "#{base}/#{call.id}/avisar_admin", headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(avisos.count).to eq(0)
    end
  end

  describe 'espera e passagem (#3512)' do
    let(:client) { instance_double(Waha::Client, c2y_call_hold: {}, c2y_call_resume: {}, c2y_call_handover: {}) }
    let(:em_curso) do
      call.update!(status: 'in_progress', accepted_by_agent_id: agent.id, started_at: 1.minute.ago)
      call
    end

    before do
      allow(motor).to receive_messages(sessao: 's1', client: client)
      allow(OnlineStatusTracker).to receive(:get_available_users)
        .and_return({ agent.id.to_s => 'online', colega.id.to_s => 'online' })
    end

    it 'motor sem "hold": a espera não acontece e o cartão não mostra os botões' do
      allow(Waha::EngineCapabilities).to receive(:hold_calls?).and_return(false)

      post "#{base}/#{em_curso.id}/hold", headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(client).not_to have_received(:c2y_call_hold)

      get "#{base}/ativa", headers: agent.create_new_auth_token, as: :json
      expect(response.parsed_body).to include('espera' => false, 'pode_passar' => false)
    end

    context 'with the engine announcing "hold"' do
      before { allow(Waha::EngineCapabilities).to receive(:hold_calls?).and_return(true) }

      it 'põe e tira da espera, só para quem está com a ligação' do
        post "#{base}/#{em_curso.id}/hold", headers: colega.create_new_auth_token, as: :json
        expect(response).to have_http_status(:conflict)

        post "#{base}/#{em_curso.id}/hold", headers: agent.create_new_auth_token, as: :json
        expect(response).to have_http_status(:ok)
        expect(response.parsed_body).to include('espera' => true, 'pode_passar' => true, 'em_espera_desde' => be_present)

        post "#{base}/#{em_curso.id}/resume", headers: agent.create_new_auth_token, as: :json
        expect(response.parsed_body).to include('em_espera_desde' => nil)
        # #3599: dentro do pedido da tela, o motor é esperado só pelo limite da tela.
        expect(client).to have_received(:c2y_call_hold).with(session: 's1', call_id: 'C1', timeout: 3, max_retries: 0)
        expect(client).to have_received(:c2y_call_resume).with(session: 's1', call_id: 'C1', timeout: 3, max_retries: 0)
      end

      it 'motor sem resposta no tempo da tela: 422 (o cartão diz que o cliente ainda ouve), e nada muda (#3599)' do
        allow(client).to receive(:c2y_call_hold).and_raise(Waha::Client::Timeout, 'sem resposta')

        post "#{base}/#{em_curso.id}/hold", headers: agent.create_new_auth_token, as: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(em_curso.reload.meta.to_h).not_to have_key(Waha::Ligacoes::Espera::CHAVE)
      end

      it 'recarregou no meio da passagem: quem passou volta com ela; o colega do falar antes não retoma (#3599)' do
        post "#{base}/#{em_curso.id}/passagem", params: { user_id: colega.id, modo: 'falar_antes' },
                                                headers: agent.create_new_auth_token, as: :json

        get "#{base}/ativa", headers: agent.create_new_auth_token, as: :json
        expect(response.parsed_body['passagem']).to include('fase' => 'tocando', 'modo' => 'falar_antes',
                                                            'colega' => colega.available_name)

        # O colega não tem ligação para retomar: o registro é de quem passou. A conversa a dois se desfaz quando o
        # áudio dele sai ao recarregar (AvisoDoMotor#lado_saiu, coberto em passagem_spec).
        get "#{base}/ativa", headers: colega.create_new_auth_token, as: :json
        expect(response).to have_http_status(:no_content)
      end

      describe 'pedidos da passagem que falam com o motor: num job, sem prender a tela (#3599)' do
        before do
          allow(client).to receive(:c2y_call_audio_url).and_return('wss://motor/c2y/calls/audio?token=lado')
          post "#{base}/#{em_curso.id}/passagem", params: { user_id: colega.id }, headers: agent.create_new_auth_token, as: :json
        end

        def passagem_id
          Waha::Ligacoes::Passagem.de(em_curso.reload)['id']
        end

        { 'recusar' => :colega, 'conectou' => :colega, 'cancelar' => :agent, 'concluir' => :agent }.each do |acao, quem|
          it "#{acao}: 202 e o job, sem chamar o motor no pedido" do
            pessoa = public_send(quem)
            id = passagem_id

            expect do
              post "#{base}/#{em_curso.id}/passagem/#{acao}", headers: pessoa.create_new_auth_token, as: :json
            end.to have_enqueued_job(Waha::Ligacoes::PedidoDaPassagemJob).with(em_curso.id, pessoa.id, acao, id)

            expect(response).to have_http_status(:accepted)
            expect(client).not_to have_received(:c2y_call_resume)
            expect(client).not_to have_received(:c2y_call_handover)
            expect(motor).not_to have_received(:ligacao)
          end
        end

        it '"Voltar para o cliente" durante a passagem também vai para o job; o cartão segue o aviso (409)' do
          expect do
            post "#{base}/#{em_curso.id}/resume", headers: agent.create_new_auth_token, as: :json
          end.to have_enqueued_job(Waha::Ligacoes::PedidoDaPassagemJob).with(em_curso.id, agent.id, 'cancelar', passagem_id)

          expect(response).to have_http_status(:conflict)
          expect(response.parsed_body).to eq('error' => 'passagem_mudou')
          expect(client).not_to have_received(:c2y_call_resume)
        end

        it 'sem passagem: 409 passagem_mudou, sem job' do
          em_curso.reload.update!(meta: em_curso.meta.except(Waha::Ligacoes::Passagem::CHAVE))

          expect do
            post "#{base}/#{em_curso.id}/passagem/recusar", headers: colega.create_new_auth_token, as: :json
          end.not_to have_enqueued_job(Waha::Ligacoes::PedidoDaPassagemJob)

          expect(response).to have_http_status(:conflict)
          expect(response.parsed_body).to eq('error' => 'passagem_mudou')
        end
      end

      it 'lista os colegas livres e passa; o colega que ficou ocupado volta 409' do
        get "#{base}/#{em_curso.id}/colegas", headers: agent.create_new_auth_token, as: :json
        expect(response.parsed_body['livres']).to contain_exactly(include('id' => colega.id, 'nome' => colega.available_name))

        post "#{base}/#{em_curso.id}/passagem", params: { user_id: colega.id, modo: 'direto' },
                                                headers: agent.create_new_auth_token, as: :json
        expect(response).to have_http_status(:ok)

        post "#{base}/#{em_curso.id}/passagem", params: { user_id: colega.id, modo: 'direto' },
                                                headers: agent.create_new_auth_token, as: :json
        expect(response).to have_http_status(:conflict)
        expect(response.parsed_body).to eq('error' => 'passagem_mudou')
      end

      it 'colega que saiu do ar entre a lista e o toque: colega_ocupado' do
        allow(OnlineStatusTracker).to receive(:get_available_users).and_return({ agent.id.to_s => 'online' })

        post "#{base}/#{em_curso.id}/passagem", params: { user_id: colega.id }, headers: agent.create_new_auth_token, as: :json

        expect(response).to have_http_status(:conflict)
        expect(response.parsed_body).to eq('error' => 'colega_ocupado')
      end

      it 'alguém da conta fora da caixa não recebe a passagem: 404, sem tocar e sem mexer no motor' do
        de_fora = create(:user, account: account, role: :agent)
        allow(OnlineStatusTracker).to receive(:get_available_users)
          .and_return({ agent.id.to_s => 'online', de_fora.id.to_s => 'online' })

        post "#{base}/#{em_curso.id}/passagem", params: { user_id: de_fora.id }, headers: agent.create_new_auth_token, as: :json

        expect(response).to have_http_status(:not_found)
        expect(client).not_to have_received(:c2y_call_hold)
        expect(Waha::Ligacoes::Passagem.de(em_curso.reload)).to be_nil
      end

      it 'o colega aceita e recebe o endereço do áudio' do
        allow(client).to receive(:c2y_call_audio_url).and_return('wss://motor/c2y/calls/audio?token=lado')
        post "#{base}/#{em_curso.id}/passagem", params: { user_id: colega.id }, headers: agent.create_new_auth_token, as: :json

        post "#{base}/#{em_curso.id}/passagem/aceitar", headers: colega.create_new_auth_token, as: :json

        expect(response.parsed_body).to include('audio_url' => 'wss://motor/c2y/calls/audio?token=lado')
      end
    end

    it 'música: quem vê a caixa lê; só quem gerencia troca' do
      allow(Waha::EngineCapabilities).to receive(:hold_calls?).and_return(true)

      get "#{base}/musica", params: { inbox_id: inbox.id }, headers: agent.create_new_auth_token, as: :json
      expect(response.parsed_body).to include('disponivel' => true, 'propria' => false, 'pode_mudar' => false,
                                              'ouvir_url' => Waha::Ligacoes::Musica::OUVIR_PADRAO)

      delete "#{base}/musica", params: { inbox_id: inbox.id }, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
    end
  end

  # #3509: o atendente liga para o cliente.
  describe 'ligar para o cliente' do
    let(:contact) do
      create(:contact, account: account, name: 'Carlos Pereira', custom_attributes: { 'waha_whatsapp_chat_id' => '5511900000001@c.us' })
    end
    let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact) }

    before do
      allow(motor).to receive_messages(liga?: true, ligar: { 'id' => 'M1', 'status' => 'ringing', 'ref' => 'r1' })
    end

    def ligar(quem = agent, ref: 'r1')
      post base, params: { conversation_id: conversation.display_id, ref: ref }, headers: quem.create_new_auth_token, as: :json
    end

    it 'liga, registra a ligação feita e devolve o endereço do áudio' do
      ligar

      expect(response).to have_http_status(:ok)
      call = Call.last
      expect(call).to have_attributes(direction: 'outgoing', provider_call_id: 'M1', accepted_by_agent_id: agent.id)
      expect(response.parsed_body).to include('audio_url' => 'wss://motor/c2y/calls/audio?token=t')
      expect(response.parsed_body['call']).to include('id' => call.id, 'conversation_display_id' => conversation.display_id)
    end

    # A caixa WAHA é um canal API, sem número: a linha da ligação feita leva a ligação, e a conversa abre sem erro (#3555).
    it 'depois de ligar, a conversa e as mensagens abrem com a linha levando a ligação feita' do
      ligar
      call = Call.last
      conversa = "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}"

      get "#{conversa}/messages", headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
      linha = response.parsed_body['payload'].find { |mensagem| mensagem['id'] == call.message_id }
      expect(linha['call']).to include('id' => call.id, 'direction' => 'outgoing', 'from_number' => nil)

      get conversa, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
    end

    it 'conta sem a flag: a rota não existe' do
      account.disable_features!('ligacoes_no_painel')

      ligar

      expect(response).to have_http_status(:not_found)
      expect(motor).not_to have_received(:ligar)
    end

    it 'quem não vê a conversa não liga' do
      ligar(create(:user, account: account, role: :agent))

      expect(response).to have_http_status(:unauthorized)
      expect(motor).not_to have_received(:ligar)
    end

    it 'quem só lê a conversa (conversation_view) não liga nem vê o botão' do
      leitor = create(:user, account: account, role: :agent)
      create(:inbox_member, user: leitor, inbox: inbox)
      funcao = create(:custom_role, account: account, permissions: ['conversation_view'])
      leitor.account_users.find_by(account: account).update!(custom_role: funcao)

      ligar(leitor)

      expect(response).to have_http_status(:unauthorized)
      expect(motor).not_to have_received(:ligar)
      expect(Call.count).to eq(0)

      get "#{base}/destino", params: { conversation_id: conversation.display_id }, headers: leitor.create_new_auth_token, as: :json
      expect(response.parsed_body).to eq('pode_ligar' => false)
    end

    it 'o número sem WhatsApp volta como motivo, sem registro' do
      allow(motor).to receive(:ligar).and_raise(Waha::Client::Error.new('x', status: 404))

      ligar

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to eq('error' => 'sem_whatsapp')
      expect(Call.count).to eq(0)
    end

    it 'caixa desconectada: diz a quem pedir para quem não reconecta' do
      create(:user, account: account, role: :administrator, name: 'Rita Dona', confirmed_at: Time.current)
      allow(motor).to receive(:ligar).and_raise(Waha::Client::Error.new('x', status: 409))

      ligar

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('error' => 'caixa_desconectada', 'reconnect_via' => nil, 'inbox_id' => inbox.id)
      expect(response.parsed_body['ask_names']).to include('Rita Dona')
    end

    # #3748: o rescue_from roda depois do Current.reset; o caminho vem de quem pediu, guardado no próprio pedido.
    it 'caixa desconectada: o administrador recebe o caminho para reconectar' do
      allow(motor).to receive(:ligar).and_raise(Waha::Client::Error.new('x', status: 409))

      ligar(admin)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('error' => 'caixa_desconectada', 'reconnect_via' => 'gestor', 'ask_names' => [],
                                              'hybrid' => false, 'messages_still_go' => false)
    end

    # Pelo token de API não há o `@user` do painel: quem pediu vem do Current, guardado antes do serviço.
    it 'caixa desconectada pelo token de API: responde a quem pedir, sem quebrar' do
      allow(motor).to receive(:ligar).and_raise(Waha::Client::Error.new('x', status: 409))

      post base, params: { conversation_id: conversation.display_id, ref: 'r1' },
                 headers: { api_access_token: agent.access_token.token }, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('error' => 'caixa_desconectada', 'reconnect_via' => nil)
    end

    describe 'contato só com o telefone: o endereço real vem do WhatsApp (#3564)' do
      before { contact.update!(custom_attributes: {}, phone_number: '+5511987654321') }

      it 'liga para o endereço que o WhatsApp devolveu (sem o nono dígito) e o guarda no contato' do
        allow(motor).to receive(:endereco_do_numero).with('5511987654321').and_return('551187654321@c.us')

        ligar

        expect(response).to have_http_status(:ok)
        expect(motor).to have_received(:ligar).with(to: '551187654321@c.us', ref: 'r1')
        expect(contact.reload.custom_attributes['waha_whatsapp_chat_id']).to eq('551187654321@c.us')
      end

      it 'número sem WhatsApp: sem_whatsapp, sem ligar' do
        allow(motor).to receive(:endereco_do_numero).and_return(nil)

        ligar

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body).to eq('error' => 'sem_whatsapp')
        expect(motor).not_to have_received(:ligar)
      end

      it 'caixa desconectada na consulta: diz a quem pedir, como na ligação' do
        create(:user, account: account, role: :administrator, name: 'Rita Dona', confirmed_at: Time.current)
        allow(motor).to receive(:endereco_do_numero).and_raise(Waha::Client::Error.new('x', status: 422))

        ligar

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body).to include('error' => 'caixa_desconectada', 'inbox_id' => inbox.id)
        expect(response.parsed_body['ask_names']).to include('Rita Dona')
      end

      it 'motor sem resposta na consulta: nao_ligou (o cartão oferece Tentar de novo), não erro de servidor' do
        allow(motor).to receive(:endereco_do_numero).and_raise(Waha::Client::Timeout.new('x'))

        ligar

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body).to eq('error' => 'nao_ligou')
        expect(Call.count).to eq(0)
      end

      it 'cancelou no cartão antes de o servidor ligar: o pedido com aquele ref não chama o cliente' do
        allow(motor).to receive(:endereco_do_numero).and_return('551187654321@c.us')

        post "#{base}/desistir", params: { ref: 'r1' }, headers: agent.create_new_auth_token, as: :json
        expect(response).to have_http_status(:no_content)
        ligar

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body).to eq('error' => 'cancelada')
        expect(motor).not_to have_received(:ligar)
        expect(Call.count).to eq(0)
      end

      it 'ref maior que um uuid: recusa sem gravar a marca' do
        post "#{base}/desistir", params: { ref: 'x' * 65 }, headers: agent.create_new_auth_token, as: :json

        expect(response).to have_http_status(:unprocessable_entity)
      end
    end

    it 'já em ligação (em outra aba ou aparelho): diz qual, para o cartão levar até ela' do
      outra = create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C0',
                            status: 'in_progress', accepted_by_agent: agent, started_at: 1.minute.ago)

      ligar

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('error' => 'em_ligacao')
      expect(response.parsed_body['outra']).to include('id' => outra.id, 'status' => 'in-progress', 'direction' => 'inbound')
      expect(motor).not_to have_received(:ligar)
    end

    it 'já em ligação no meio de uma passagem que ele começou: a outra volta com ela ("Abrir a ligação", #3599)' do
      create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C0',
                    status: 'in_progress', accepted_by_agent: agent, started_at: 1.minute.ago,
                    meta: { 'passagem' => { 'id' => 'p1', 'de' => agent.id, 'para' => [], 'fase' => 'falando',
                                            'modo' => 'falar_antes', 'aceito_nome' => 'Bruno', 'desde' => 1_700_000_100 } })

      ligar

      expect(response.parsed_body.dig('outra', 'passagem')).to include('fase' => 'falando', 'colega' => 'Bruno')
    end

    it 'já em ligação feita por ele: a outra diz a direção, para voltar como feita (com "Tentar de novo")' do
      create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'M0',
                    direction: :outgoing, status: 'in_progress', accepted_by_agent: agent, started_at: 1.minute.ago)

      ligar

      expect(response.parsed_body).to include('error' => 'em_ligacao')
      expect(response.parsed_body['outra']).to include('call_id' => 'M0', 'direction' => 'outbound')
    end

    describe 'a ligação feita é de quem ligou (#3509, revisão)' do
      let(:feita) do
        create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'M1',
                      direction: :outgoing, status: 'ringing', accepted_by_agent: agent)
      end

      it 'o colega não atende, não recusa nem desliga' do
        %w[accept reject terminate].each do |acao|
          post "#{base}/#{feita.id}/#{acao}", headers: colega.create_new_auth_token, as: :json

          expect(response).to have_http_status(:unauthorized)
        end
        expect(motor).not_to have_received(:encerrar)
        expect(feita.reload).to have_attributes(status: 'ringing', accepted_by_agent_id: agent.id)
      end

      it 'o administrador desliga; quem ligou não "atende" a própria ligação' do
        post "#{base}/#{feita.id}/accept", headers: agent.create_new_auth_token, as: :json
        expect(response).to have_http_status(:unprocessable_entity)
        expect(motor).not_to have_received(:aceitar)

        post "#{base}/#{feita.id}/terminate", headers: admin.create_new_auth_token, as: :json
        expect(response).to have_http_status(:ok)
        expect(feita.reload).to have_attributes(status: 'no_answer', end_reason: 'cancelled_here', accepted_by_agent_id: agent.id)
      end

      it 'o cartão desistiu de esperar: desliga como "não atendeu"' do
        post "#{base}/#{feita.id}/terminate", params: { sem_resposta: true }, headers: agent.create_new_auth_token, as: :json

        expect(response).to have_http_status(:ok)
        expect(feita.reload).to have_attributes(status: 'no_answer', end_reason: 'ringing_timeout')
      end
    end

    it 'destino: diz se dá para ligar, pela conversa ou pelo contato' do
      get "#{base}/destino", params: { conversation_id: conversation.display_id }, headers: agent.create_new_auth_token, as: :json
      expect(response.parsed_body).to eq('pode_ligar' => true, 'conversation_id' => conversation.display_id, 'inbox_id' => inbox.id)

      get "#{base}/destino", params: { contact_id: contact.id }, headers: agent.create_new_auth_token, as: :json
      expect(response.parsed_body).to include('pode_ligar' => true, 'conversation_id' => conversation.display_id)

      allow(motor).to receive(:liga?).and_return(false)
      get "#{base}/destino", params: { conversation_id: conversation.display_id }, headers: agent.create_new_auth_token, as: :json
      expect(response.parsed_body).to eq('pode_ligar' => false)
    end

    it 'destino: conversa que a pessoa não vê não conta' do
      de_fora = create(:user, account: account, role: :agent)

      get "#{base}/destino", params: { contact_id: contact.id }, headers: de_fora.create_new_auth_token, as: :json

      expect(response.parsed_body).to eq('pode_ligar' => false)
    end
  end

  describe 'limite de ligações feitas por dia (#3509)' do
    it 'quem gerencia a caixa liga, muda e desliga; quem só vê não muda' do
      patch "#{base}/limite", params: { inbox_id: inbox.id, limite_por_dia: 20 }, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to include('limite_por_dia' => 20, 'feitas_hoje' => 0, 'pode_mudar' => true)

      patch "#{base}/limite", params: { inbox_id: inbox.id, limite_por_dia: nil }, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body).to include('limite_por_dia' => nil)

      patch "#{base}/limite", params: { inbox_id: inbox.id, limite_por_dia: 5 }, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
      expect(Waha::Ligacoes::Limite.new(inbox.reload).por_dia).to be_nil
    end
  end

  # #3508: "Tentar de novo" o resumo de uma ligação gravada.
  it 'pede o resumo de novo e a conversa já mostra que está sendo feito' do
    call.update!(status: 'completed', meta: { 'gravacao' => { 'estado' => 'pronta' }, 'resumo' => { 'estado' => 'nao_deu' } })

    expect { post "#{base}/#{call.id}/resumir", headers: agent.create_new_auth_token, as: :json }
      .to have_enqueued_job(Waha::Ligacoes::ResumoJob).with(call.id)

    expect(response).to have_http_status(:accepted)
    expect(Waha::Ligacoes::Resumo.estado(call.reload)).to eq('fazendo')
  end

  it 'sem a gravação guardada não há o que resumir, e quem não vê a conversa não pede' do
    post "#{base}/#{call.id}/resumir", headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_entity)

    call.update!(meta: { 'gravacao' => { 'estado' => 'pronta' } })
    de_fora = create(:user, account: account, role: :agent)
    expect { post "#{base}/#{call.id}/resumir", headers: de_fora.create_new_auth_token, as: :json }
      .not_to have_enqueued_job(Waha::Ligacoes::ResumoJob)
    expect(response).to have_http_status(:unauthorized)
  end

  # #3606: a ligação da agente de IA sem gravação se resume pelas falas dela; "Não deu" tem o mesmo "Tentar de novo".
  it 'pede de novo o resumo das falas da agente de IA na ligação que terminou sem gravação' do
    call.update!(status: 'completed', meta: { 'agente_ia' => 7, 'falas_ao_vivo' => [{ 'lado' => 'cliente', 'texto' => 'Oi', 't' => 1 }],
                                              'resumo' => { 'estado' => 'nao_deu' } })

    expect { post "#{base}/#{call.id}/resumir", headers: agent.create_new_auth_token, as: :json }
      .to have_enqueued_job(Waha::Ligacoes::ResumoJob).with(call.id)

    expect(response).to have_http_status(:accepted)
    expect(Waha::Ligacoes::Resumo.estado(call.reload)).to eq('fazendo')
  end

  # #3759: o mesmo "Tentar de novo" na ligação da API oficial que a agente atendeu pela porta.
  it 'pede de novo o resumo das falas na ligação da API oficial que a agente de IA atendeu' do
    da_porta = create(:call, account: account, inbox: inbox, conversation: conversation, provider: :whatsapp, provider_call_id: 'wacid.1',
                             status: 'completed', meta: { 'agente_ia' => 7, 'falas_ao_vivo' => [{ 'lado' => 'cliente', 'texto' => 'Oi', 't' => 1 }],
                                                          'resumo' => { 'estado' => 'nao_deu' } })

    expect { post "#{base}/#{da_porta.id}/resumir", headers: agent.create_new_auth_token, as: :json }
      .to have_enqueued_job(Waha::Ligacoes::ResumoJob).with(da_porta.id)
    expect(response).to have_http_status(:accepted)
  end

  it 'na conta só com a porta oficial (sem as ligações do painel), o "Tentar de novo" também acha a ligação' do
    account.disable_features!(Waha::Ligacoes::Chave::FLAG)
    account.enable_features!(Whatsapp::Ligacoes::PortaOficial::FLAG)
    da_porta = create(:call, account: account, inbox: inbox, conversation: conversation, provider: :whatsapp, provider_call_id: 'wacid.2',
                             status: 'completed', meta: { 'agente_ia' => 7, 'falas_ao_vivo' => [{ 'lado' => 'cliente', 'texto' => 'Oi', 't' => 1 }],
                                                          'resumo' => { 'estado' => 'nao_deu' } })

    with_modified_env(PORTA_OFICIAL_URL: 'http://porta:8090', PORTA_OFICIAL_API_SEGREDO: 'segredo-da-api-de-teste-com-32-caracteres',
                      PORTA_OFICIAL_AUDIO_SEGREDO: 'segredo-do-audio-de-teste-com-32-caracteres') do
      post "#{base}/#{da_porta.id}/resumir", headers: agent.create_new_auth_token, as: :json
    end
    expect(response).to have_http_status(:accepted)
  end

  it 'sem gravação e sem as falas da agente de IA, ou com a ligação em curso, não há o que resumir' do
    call.update!(status: 'completed', meta: { 'agente_ia' => 7, 'resumo' => { 'estado' => 'nao_deu' } })
    post "#{base}/#{call.id}/resumir", headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_entity)

    call.update!(status: 'in_progress', meta: { 'agente_ia' => 7, 'falas_ao_vivo' => [{ 'lado' => 'cliente', 'texto' => 'Oi', 't' => 1 }] })
    expect { post "#{base}/#{call.id}/resumir", headers: agent.create_new_auth_token, as: :json }
      .not_to have_enqueued_job(Waha::Ligacoes::ResumoJob)
    expect(response).to have_http_status(:unprocessable_entity)
  end

  it 'não começa um segundo resumo: o que está sendo feito agora ou já pronto responde 409' do
    call.update!(status: 'completed', meta: { 'gravacao' => { 'estado' => 'pronta' },
                                              'resumo' => { 'estado' => 'fazendo', 'em' => Time.current.to_i } })

    expect { post "#{base}/#{call.id}/resumir", headers: agent.create_new_auth_token, as: :json }
      .not_to have_enqueued_job(Waha::Ligacoes::ResumoJob)
    expect(response).to have_http_status(:conflict)

    call.update!(meta: call.meta.merge('resumo' => { 'estado' => 'pronto' }))
    post "#{base}/#{call.id}/resumir", headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:conflict)

    call.update!(meta: call.meta.merge('resumo' => { 'estado' => 'fazendo', 'em' => 1.hour.ago.to_i }))
    expect { post "#{base}/#{call.id}/resumir", headers: agent.create_new_auth_token, as: :json }
      .to have_enqueued_job(Waha::Ligacoes::ResumoJob).with(call.id)
    expect(response).to have_http_status(:accepted)
  end
end
