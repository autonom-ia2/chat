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
                                            'conversation_display_id' => conversation.display_id)
  end

  it 'quem só vê a caixa lê a chave sem poder mudar; mudar é de quem gerencia a caixa' do
    account.enable_features!('whatsapp_rich_native')
    get "#{base}/chave", params: { inbox_id: inbox.id }, headers: agent.create_new_auth_token, as: :json

    expect(response.parsed_body).to eq('disponivel' => true, 'motivo' => nil, 'ligada' => true, 'pode_mudar' => false)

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

    expect(response.parsed_body).to eq('disponivel' => true, 'motivo' => nil, 'ligada' => true, 'pode_mudar' => true)
    expect(client).to have_received(:update_session)
      .with('s1', config: { 'proxy' => { 'server' => 'p' }, 'c2yCalls' => { 'enabled' => true } })
    expect(channel.reload.additional_attributes['c2y_calls']).to be(true)

    allow(client).to receive(:get_session).and_return({ 'status' => 'SCAN_QR_CODE', 'config' => {} })
    patch "#{base}/chave", params: { inbox_id: inbox.id, ligada: false }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(channel.reload.additional_attributes['c2y_calls']).to be(true)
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
        expect(client).to have_received(:c2y_call_resume).with(session: 's1', call_id: 'C1')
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
      expect(response.parsed_body).to include('disponivel' => true, 'propria' => false, 'pode_mudar' => false)

      delete "#{base}/musica", params: { inbox_id: inbox.id }, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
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
