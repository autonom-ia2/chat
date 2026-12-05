require 'rails_helper'

RSpec.describe 'WAHA inboxes API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:channel) do
    create(:channel_api, account: account,
                         additional_attributes: { 'provider' => 'waha', 'session' => 'sessao-teste' })
  end
  let(:inbox) { channel.inbox }
  let(:client) { instance_double(Waha::Client) }

  before { allow(Waha::Client).to receive(:new).and_return(client) }

  describe 'POST /api/v1/accounts/{account.id}/waha_inboxes (#2478)' do
    let(:path) { "/api/v1/accounts/#{account.id}/waha_inboxes" }
    let(:params) { { phone: '5511999999999', name: 'Reserva' } }

    def waha_channel(target_account)
      create(:channel_api, account: target_account,
                           additional_attributes: { 'provider' => 'waha', 'session' => '5511999999999' })
    end

    before { allow(Waha::Config).to receive(:enabled?).and_return(true) }

    it 'answers with the inbox the account already has for the number, so the screen goes on to the QR' do
      existing = waha_channel(account).inbox
      allow(client).to receive(:get_session).and_return({ 'status' => 'SCAN_QR_CODE' })

      expect do
        post path, params: params, headers: admin.create_new_auth_token, as: :json
      end.not_to change(Inbox, :count)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq('id' => existing.id, 'name' => existing.name, 'existing' => true)
    end

    it 'tells the number is in use by another account' do
      waha_channel(create(:account))

      post path, params: params, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to eq('error' => 'phone_in_another_account')
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/waha_inboxes/{inbox_id}/reconnect' do
    let(:path) { "/api/v1/accounts/#{account.id}/waha_inboxes/#{inbox.id}/reconnect" }

    before { allow(client).to receive(:list_apps).with('sessao-teste', timeout: 3, max_retries: 0).and_return([]) }

    it 'logs out and lets the running session start pairing again' do
      allow(client).to receive(:logout_session).with('sessao-teste')
      allow(client).to receive(:get_session).with('sessao-teste').and_return({ 'status' => 'STARTING' })
      allow(client).to receive(:start_session)

      post path, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
      expect(client).not_to have_received(:start_session)
    end

    it 'starts a stopped session, which logout alone does not restart' do
      allow(client).to receive(:logout_session).with('sessao-teste')
      allow(client).to receive(:get_session).with('sessao-teste').and_return({ 'status' => 'STOPPED' })
      allow(client).to receive(:start_session).with('sessao-teste')

      post path, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
      expect(client).to have_received(:start_session).with('sessao-teste')
    end

    it 'restarts the session when logout fails' do
      allow(client).to receive(:logout_session).and_raise(Waha::Client::Error, 'boom')
      allow(client).to receive(:restart_session).with('sessao-teste')
      allow(client).to receive(:get_session).and_return({ 'status' => 'STARTING' })

      post path, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
      expect(client).to have_received(:restart_session).with('sessao-teste')
    end

    # #3390: a tela não conseguia ver o estado da caixa.
    context 'with only_if_out' do
      before do
        allow(client).to receive(:logout_session)
        allow(client).to receive(:restart_session)
      end

      %w[WORKING STARTING].each do |remote|
        it "keeps the login of an inbox in #{remote}" do
          allow(client).to receive(:get_session).with('sessao-teste', timeout: 5, max_retries: 0).and_return({ 'status' => remote })

          post path, params: { only_if_out: true }, headers: admin.create_new_auth_token, as: :json

          expect(response).to have_http_status(:success)
          expect(client).not_to have_received(:logout_session)
          expect(client).not_to have_received(:restart_session)
        end
      end

      it 'asks nothing from an engine that does not answer' do
        allow(client).to receive(:get_session).and_raise(Waha::Client::Timeout, 'boom')

        post path, params: { only_if_out: true }, headers: admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(:service_unavailable)
        expect(response.parsed_body).to eq('error' => 'engine_unavailable')
        expect(client).not_to have_received(:logout_session)
        expect(client).not_to have_received(:restart_session)
      end

      it 'asks nothing from an engine that does not answer the check that comes first' do
        allow(client).to receive(:list_apps).and_raise(Waha::Client::Timeout, 'boom')
        allow(client).to receive(:get_session)

        post path, params: { only_if_out: true }, headers: admin.create_new_auth_token, as: :json

        expect(response.parsed_body).to eq('error' => 'engine_unavailable')
        expect(client).not_to have_received(:get_session)
        expect(client).not_to have_received(:logout_session)
        expect(client).not_to have_received(:restart_session)
      end

      # Logo depois de o motor voltar, a caixa boa ainda aparece em STOPPED: o logout apagaria o login dela.
      %w[STOPPED FAILED SCAN_QR_CODE PASSKEY_REQUIRED PASSKEY_CONFIRMATION_REQUIRED].each do |remote|
        it "only restarts a session in #{remote}, which keeps the login it has" do
          allow(client).to receive(:get_session).and_return({ 'status' => remote })

          post path, params: { only_if_out: true }, headers: admin.create_new_auth_token, as: :json

          expect(response.parsed_body).to eq('status' => 'connecting')
          expect(client).to have_received(:restart_session).with('sessao-teste')
          expect(client).not_to have_received(:logout_session)
        end
      end
    end

    it 'does not create another inbox' do
      allow(client).to receive(:logout_session)
      allow(client).to receive(:get_session).and_return({ 'status' => 'STOPPED' })
      allow(client).to receive(:start_session)
      inbox

      expect do
        post path, headers: admin.create_new_auth_token, as: :json
      end.not_to change(Inbox, :count)
    end

    it 'is not available to agents' do
      agent = create(:user, account: account, role: :agent)

      post path, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  # #1941, item 5: só o estado da conexão, para a faixa da lista da caixa. Quem vê a caixa vê; sem QR nem telefone.
  describe 'GET /api/v1/accounts/{account.id}/waha_inboxes/{inbox_id}/status' do
    let(:path) { "/api/v1/accounts/#{account.id}/waha_inboxes/#{inbox.id}/status" }
    let(:agent) { create(:user, account: account, role: :agent) }

    it 'tells a member of the inbox the connection state, without the QR or the phone' do
      create(:inbox_member, user: agent, inbox: inbox)
      allow(client).to receive(:get_session).with('sessao-teste', timeout: 5, max_retries: 0)
                                            .and_return({ 'status' => 'SCAN_QR_CODE', 'me' => { 'id' => '5511@c.us' } })
      allow(client).to receive(:qr_value)

      get path, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
      expect(response.parsed_body).to eq('status' => 'awaiting_scan', 'connected' => false, 'reconnect_via' => nil, 'ask_names' => [])
      expect(client).not_to have_received(:qr_value)
    end

    it 'answers unknown when the engine does not answer' do
      allow(client).to receive(:get_session).and_raise(Waha::Client::Error, 'boom')

      get path, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to eq('status' => 'unknown', 'connected' => false)
    end

    it 'keeps the answer for a while, so an open list does not hit the engine every time' do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      allow(client).to receive(:get_session).and_return({ 'status' => 'WORKING' })

      2.times { get path, headers: admin.create_new_auth_token, as: :json }

      expect(response.parsed_body).to eq('status' => 'connected', 'connected' => true)
      expect(client).to have_received(:get_session).once
    end

    it 'asks the engine again a few seconds after it did not answer' do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      respostas = [Waha::Client::Error.new('boom'), { 'status' => 'WORKING' }]
      allow(client).to receive(:get_session) { (resposta = respostas.shift).is_a?(Exception) ? raise(resposta) : resposta }

      get path, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body['status']).to eq('unknown')

      get path, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body['status']).to eq('unknown')
      expect(client).to have_received(:get_session).once

      travel(12.seconds) { get path, headers: admin.create_new_auth_token, as: :json }
      expect(response.parsed_body['status']).to eq('connected')
    end

    it 'is not available to an agent outside the inbox' do
      get path, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'refuses an inbox that is not a WAHA inbox' do
      other = create(:channel_api, account: account).inbox

      get "/api/v1/accounts/#{account.id}/waha_inboxes/#{other.id}/status", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  describe 'GET /api/v1/accounts/{account.id}/waha_inboxes/{inbox_id}/connection' do
    let(:path) { "/api/v1/accounts/#{account.id}/waha_inboxes/#{inbox.id}/connection" }

    before { allow(client).to receive(:list_apps).with('sessao-teste', timeout: 3, max_retries: 0).and_return([]) }

    # Fora de SCAN_QR_CODE o motor segura o pedido do QR Code por até 10 s, e a tela repete a consulta.
    { 'FAILED' => 'failed', 'STARTING' => 'connecting', 'STOPPED' => 'disconnected', 'OUTRO' => 'unknown' }.each do |remote, status|
      it "does not ask for the QR code of a session in #{remote}" do
        allow(client).to receive(:get_session).and_return({ 'status' => remote })
        allow(client).to receive(:qr_value)

        get path, headers: admin.create_new_auth_token, as: :json

        expect(response.parsed_body).to include('status' => status, 'connected' => false, 'qr' => nil)
        expect(client).not_to have_received(:qr_value)
      end
    end

    it 'does not ask for the QR code when the engine does not answer' do
      allow(client).to receive(:get_session).and_raise(Waha::Client::Timeout, 'timeout')
      allow(client).to receive(:qr_value)

      get path, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to include('status' => 'unknown', 'qr' => nil)
      expect(client).not_to have_received(:qr_value)
    end

    it 'brings the QR code of a session waiting for the scan' do
      allow(client).to receive(:get_session).and_return({ 'status' => 'SCAN_QR_CODE' })
      allow(client).to receive(:qr_value).with('sessao-teste').and_return({ 'value' => 'codigo' })

      get path, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to include('status' => 'awaiting_scan', 'qr' => 'codigo')
    end

    it 'answers without the QR code when the session left the waiting state in between' do
      allow(client).to receive(:get_session).and_return({ 'status' => 'SCAN_QR_CODE' })
      allow(client).to receive(:qr_value).and_raise(Waha::Client::Timeout, 'timeout')

      get path, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
      expect(response.parsed_body).to include('status' => 'awaiting_scan', 'qr' => nil)
    end
  end

  # #3326: quem gerencia continua como antes; o conector desligado por um membro não conta como caixa conectada.
  describe 'conexão da caixa que caiu (#3326)' do
    include_context 'with motor do whatsapp'

    let(:numero) { '5511900000001' }
    let(:caixa) { caixa_waha(account) }
    let(:base) { "/api/v1/accounts/#{account.id}/waha_inboxes/#{caixa.id}" }

    def status_para(pessoa)
      get "#{base}/status", headers: pessoa.create_new_auth_token, as: :json
      response.parsed_body
    end

    def connection
      get "#{base}/connection", headers: admin.create_new_auth_token, as: :json
      response.parsed_body
    end

    it 'diz a cada pessoa como ela reconecta, ou a quem pedir' do
      caixa
      conferir!
      motor.mudar!(numero, 'FAILED')
      admin.update!(name: 'Carla')
      membro = membro_da(caixa)

      expect(status_para(admin)).to include('reconnect_via' => 'gestor', 'ask_names' => [])
      expect(status_para(membro)).to include('reconnect_via' => 'membro', 'ask_names' => [])
      with_modified_env(WAHA_RECONEXAO_DO_MEMBRO_CONTAS: nil) do
        expect(status_para(membro)).to include('reconnect_via' => nil, 'ask_names' => ['Carla'])
      end

      convite = { 'autonomia_invite_connection' => { 'user_id' => membro.id } }
      caixa.channel.update!(additional_attributes: caixa.channel.additional_attributes.merge(convite))
      expect(status_para(membro)).to include('reconnect_via' => 'convite')
    end

    it 'com outra caixa na mesma sessão, o membro vê a quem pedir, e quem gerencia continua com o botão' do
      caixa
      conferir!
      caixa_irma(caixa, nome: 'Vendas Antiga')
      motor.mudar!(numero, 'FAILED')
      admin.update!(name: 'Carla')

      expect(status_para(membro_da(caixa))).to include('reconnect_via' => nil, 'ask_names' => ['Carla'])
      expect(status_para(admin)).to include('reconnect_via' => 'gestor', 'ask_names' => [])
    end

    it 'com o conector desligado, a caixa não aparece conectada nem mostra QR Code, e reconectar o liga de volta' do
      caixa
      motor.apps["app_#{numero}"]['enabled'] = false
      Waha::Conexao.aberta_da(caixa).update!(conector_desligado_em: Time.current)
      Waha::Conexoes::Pedido.new(caixa.id).abrir!(Waha::Conexoes::Pedido::MEMBRO)
      expect(connection).to include('status' => 'connecting', 'connected' => false, 'qr' => nil)

      # Ninguém mais está reconectando: quem gerencia precisa do botão.
      Waha::Conexoes::Pedido.new(caixa.id).encerrar!
      expect(connection).to include('status' => 'disconnected', 'connected' => false, 'qr' => nil)
      expect(status_para(admin)).to include('status' => 'disconnected', 'reconnect_via' => 'gestor')

      post "#{base}/reconnect", headers: admin.create_new_auth_token, as: :json
      expect(motor.ligado?("app_#{numero}")).to be(true)
      expect(connection).to include('status' => 'awaiting_scan', 'qr' => "qr-de-#{numero}")
    end

    it 'sessão que perdeu a internet e ficou ligando sem fim: na queda confirmada, a faixa aparece e a tela dá o botão' do
      caixa
      conferir!
      motor.mudar!(numero, 'STARTING')
      expect(connection['status']).to eq('connecting')

      aberta(caixa).update!(caiu_em: 1.hour.ago, confirmada_em: Time.current)
      expect(connection['status']).to eq('disconnected')
      expect(status_para(admin)).to include('status' => 'disconnected', 'reconnect_via' => 'gestor')

      post "#{base}/reconnect", headers: admin.create_new_auth_token, as: :json
      motor.mudar!(numero, 'STARTING')
      expect(connection['status']).to eq('connecting')
    end

    it 'outro número conectado: avisa, sem desconectar, e registra a volta e quem reconectou' do
      caixa
      conferir!
      post "#{base}/reconnect", headers: admin.create_new_auth_token, as: :json
      motor.ler_qr!(numero, '5521911112222')

      expect(connection).to include('connected' => true, 'wrong_phone' => true, 'inbox_phone' => numero)
      expect(motor.status(numero)).to eq('WORKING')
      expect(Waha::Conexao.where(inbox: caixa).order(:id).first).to have_attributes(voltou_em: be_present, reconectada_por: admin)
    end

    # #3349: a configuração da caixa é conferida antes de reconectar.
    it 'configuração que não confere: a tela diz, sem QR Code e sem mexer na sessão, e a outra caixa continua como antes' do
      de_fora = caixa_waha(create(:account), numero: '5511900000002')
      motor.mudar!('5511900000002', 'SCAN_QR_CODE', login: nil)
      caixa.channel.update!(additional_attributes: { 'provider' => 'waha', 'session' => '5511900000002', 'app_id' => 'app_5511900000002' })

      expect(connection).to include('status' => 'blocked', 'connected' => false, 'phone' => nil, 'qr' => nil)
      post "#{base}/reconnect", headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      # #3407 frente D: o número é de outra conta, e a tela não diz de qual caixa.
      expect(response.parsed_body).to eq('error' => 'connector_mismatch', 'reason' => 'other_account')
      expect(motor.chamadas).not_to include(:qr_value, :get_session, :logout_session, :restart_session, :start_session)

      dono = create(:user, account: de_fora.account, role: :administrator)
      get "/api/v1/accounts/#{de_fora.account_id}/waha_inboxes/#{de_fora.id}/connection", headers: dono.create_new_auth_token, as: :json
      expect(response.parsed_body).to include('status' => 'awaiting_scan', 'qr' => 'qr-de-5511900000002')
    end

    # O motor só aceita um conector por sessão. Com o conector de cada uma, as duas reconectam. Com o de só uma, a outra não mexe
    # na sessão dela (#3407 frente D): a tela diz qual é a caixa que está com o número.
    it 'duas caixas da conta na mesma sessão: com o conector de cada uma, as duas reconectam; com o de só uma, a outra leva a ela' do
      irma = caixa_irma(caixa, nome: 'Vendas Nova')
      endereco = ->(inbox) { "/api/v1/accounts/#{account.id}/waha_inboxes/#{inbox.id}" }

      [caixa, irma].each do |inbox|
        post "#{endereco.call(inbox)}/reconnect", headers: admin.create_new_auth_token, as: :json
        expect(response).to have_http_status(:success)
        get "#{endereco.call(inbox)}/connection", headers: admin.create_new_auth_token, as: :json
        expect(response.parsed_body).to include('status' => 'awaiting_scan', 'qr' => "qr-de-#{numero}")
      end

      motor.apps.delete("app_#{numero}")
      chamadas = motor.chamadas.size
      post "#{endereco.call(caixa)}/reconnect", headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to eq('error' => 'connector_mismatch', 'reason' => 'same_account',
                                         'other_inbox' => { 'id' => irma.id, 'name' => 'Vendas Nova' })
      get "#{endereco.call(caixa)}/connection", headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body).to include('status' => 'blocked', 'reason' => 'same_account', 'qr' => nil)
      expect(motor.chamadas.drop(chamadas).uniq).to eq([:list_apps])

      post "#{endereco.call(irma)}/reconnect", headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:success)
    end

    # #3407 frente D: a sobra é reaproveitada sozinha. De pé, ela parecia conectada sem levar mensagem a lugar nenhum. A tela consulta
    # a cada 3 s e prende uma linha do servidor: ela só pede, uma vez, e o reaproveitamento roda num job.
    describe 'a sobra vista ao abrir a tela' do
      before do
        caixa
        motor.apps["app_#{numero}"]['config'].merge!('inboxId' => 0, 'inboxIdentifier' => 'apagada')
        %i[pedido falhou].each { |marca| Redis::Alfred.delete(Waha::Conexoes::ReaproveitarSobraJob.chave(caixa, marca)) }
      end

      it 'conector de uma caixa apagada desta conta: a tela pede uma vez só, e a caixa toma o lugar dela com o mesmo login' do
        3.times { expect(connection).to include('status' => 'connecting', 'qr' => nil) }
        expect(Waha::Conexoes::ReaproveitarSobraJob).to have_been_enqueued.once
        expect(motor.chamadas).not_to include(:update_session, :delete_session, :create_session)

        perform_enqueued_jobs

        expect(connection).to include('status' => 'connected')
        conectores = motor.apps.values.select { |app| app['session'] == numero && app['app'] == 'chatwoot' }
        expect(conectores.map { |app| app.dig('config', 'inboxIdentifier') }).to eq([caixa.channel.identifier])
        expect(motor.chamadas).not_to include(:delete_session, :create_session)
      end

      it 'o reaproveitamento falhou: a tela mostra o botão de reconectar e não pede de novo na hora' do
        connection
        allow(Waha::Client).to receive(:new).and_raise(Waha::Client::Timeout, 'sem resposta')
        perform_enqueued_jobs
        allow(Waha::Client).to receive(:new).and_return(motor)

        expect { expect(connection).to include('status' => 'disconnected', 'qr' => nil) }
          .not_to have_enqueued_job(Waha::Conexoes::ReaproveitarSobraJob)
      end
    end

    it 'a sessão só tem o conector de uma caixa apagada de outra conta: nasce de novo, sem o WhatsApp logado nela, e o QR Code aparece' do
      caixa
      motor.apps["app_#{numero}"]['config'].merge!('accountId' => 0, 'inboxId' => 0, 'inboxIdentifier' => 'apagada')

      post "#{base}/reconnect", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
      expect(motor.chamadas).to include(:delete_session, :create_session)
      conectores = motor.apps.values.select { |app| app['session'] == numero && app['app'] == 'chatwoot' }
      expect(conectores.map { |app| app.dig('config', 'inboxIdentifier') }).to eq([caixa.channel.identifier])
      expect(connection).to include('status' => 'awaiting_scan', 'qr' => "qr-de-#{numero}")
    end

    it 'o número está numa caixa viva de outra conta: nada muda no motor, e a tela diz o passo sem dizer qual caixa é' do
      de_fora = create(:channel_api, account: create(:account), additional_attributes: { 'provider' => 'waha', 'session' => 'antiga' })
      caixa
      motor.apps["app_#{numero}"]['config'].merge!('accountId' => de_fora.account_id, 'inboxId' => de_fora.inbox.id,
                                                   'inboxIdentifier' => de_fora.identifier)

      expect(connection).to include('status' => 'blocked', 'reason' => 'other_account', 'qr' => nil)
      expect(connection).not_to have_key('other_inbox')
      post "#{base}/reconnect", headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body).to eq('error' => 'connector_mismatch', 'reason' => 'other_account')
      expect(motor.chamadas.uniq).to eq([:list_apps])
    end

    it 'o número está conectado em outro sistema: nada muda no motor, e a tela diz o passo' do
      caixa
      motor.apps["app_#{numero}"]['config']['url'] = 'https://outro-sistema.example'
      motor.apps["app_#{numero}"]['config'].delete('inboxIdentifier')

      expect(connection).to include('status' => 'blocked', 'reason' => 'outside', 'qr' => nil)
      post "#{base}/reconnect", headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body).to eq('error' => 'connector_mismatch', 'reason' => 'outside')
      expect(motor.chamadas.uniq).to eq([:list_apps])
    end

    it 'sessão do WhatsApp Híbrido gravada numa caixa do WhatsApp API: não confere' do
      caixa
      motor.apps.clear
      oficial = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
      WhatsappHybrid::Connection.create!(account: account, inbox: oficial, session_name: numero)

      expect(connection).to include('status' => 'blocked', 'qr' => nil)
    end

    it 'caixa antiga continua reconectando: conector com outro id, com o endereço antigo do painel, ou sem conector' do
      app = motor.apps.delete("app_#{caixa.channel.additional_attributes['session']}")
      [app.merge('id' => 'app_novo'), app.deep_merge('config' => { 'url' => 'https://antigo.example' }),
       app.deep_merge('config' => { 'inboxIdentifier' => 'trocado' }), nil].each do |no_motor|
        motor.apps.clear
        motor.apps[no_motor['id']] = no_motor if no_motor
        post "#{base}/reconnect", headers: admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(:success)
        expect(connection).to include('status' => 'awaiting_scan', 'qr' => "qr-de-#{numero}")
      end
    end

    it 'um membro está reconectando: quem gerencia vê quem é, e a tela não recomeça por cima (#3407 E14)' do
      caixa
      conferir!
      motor.mudar!(numero, 'STARTING')
      Waha::Conexoes::Pedido.new(caixa.id).abrir!(Waha::Conexoes::Pedido::MEMBRO, nome: 'Bruno')

      expect(connection).to include('status' => 'connecting', 'other_person' => 'Bruno', 'qr' => nil)
    end

    describe 'código para conectar sem o QR Code (#3407 E13)' do
      def pedir_codigo
        post "#{base}/request_code", headers: admin.create_new_auth_token, as: :json
        response.parsed_body
      end

      before do
        caixa
        conferir!
      end

      it 'esperando a leitura: devolve o código do número da caixa' do
        motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)

        expect(pedir_codigo).to eq('code' => 'COD-0001')
      end

      it 'conectada: não gera código' do
        expect(pedir_codigo).to eq('error' => 'not_awaiting_scan')
        expect(motor.chamadas).not_to include(:request_pairing_code)
      end

      it 'motor sem resposta: a tela diz que o problema é do nosso lado' do
        motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)
        allow(motor).to receive(:request_pairing_code).and_raise(Waha::Client::Timeout, 'x')

        expect(pedir_codigo).to eq('error' => 'engine_unavailable')
        expect(response).to have_http_status(:service_unavailable)
      end

      it 'só quem gerencia a caixa' do
        motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)
        post "#{base}/request_code", headers: membro_da(caixa).create_new_auth_token, as: :json

        expect(response).to have_http_status(:unauthorized)
        expect(motor.chamadas).not_to include(:request_pairing_code)
      end
    end

    describe 'sessão que não existe mais no motor (#3390)' do
      let(:numero) { '5511900000001' }

      def atributos
        caixa.channel.reload.additional_attributes
      end

      def conector
        motor.apps["app_#{numero}"]
      end

      def reconnect(params = nil)
        post "#{base}/reconnect", params: params, headers: admin.create_new_auth_token, as: :json
        response.parsed_body
      end

      before do
        caixa
        motor.apagar!(numero)
      end

      [nil, { only_if_out: true }].each do |params|
        it "a tela mostra a caixa desconectada, e o botão traz o QR Code da mesma caixa (#{params || 'botão comum'})" do
          expect(connection).to include('status' => 'disconnected', 'session_missing' => true, 'qr' => nil)

          expect { expect(reconnect(params)).to eq('status' => 'connecting') }.not_to change(Inbox, :count)
          expect(connection).to include('status' => 'awaiting_scan', 'session_missing' => false, 'qr' => "qr-de-#{numero}")

          motor.ler_qr!(numero, numero)
          expect(connection).to include('connected' => true, 'wrong_phone' => false)
          expect(Waha::Conexao.where(inbox: caixa).order(:id).first.reconectada_por).to eq(admin)
        end
      end

      it 'o conector refeito é o da mesma caixa, e o painel o reconhece' do
        reconnect

        expect(conector).to include('session' => numero, 'enabled' => true)
        expect(conector['config']).to include('accountId' => account.id, 'inboxId' => caixa.id, 'accountToken' => admin.access_token.token)
        expect(atributos).to include('session' => numero, 'app_id' => "app_#{numero}", 'account_token_owner_user_id' => admin.id)
        expect(caixa.channel.webhook_url).to eq("https://motor.example/webhooks/chatwoot/#{numero}/app_#{numero}")
      end

      it 'com a caixa já sendo refeita por outro toque, responde na hora, sem esperar a trava (#3407)' do
        info = ApplicationRecord.connection.raw_connection.conninfo_hash.reject { |_key, value| value.blank? }
        outra = PG.connect(info)
        outra.exec("SELECT pg_advisory_lock(hashtextextended('waha_inbox:#{numero}', 0))")

        expect(reconnect).to eq('error' => 'rebuild_in_progress')
        expect(motor.chamadas).not_to include(:create_session)
      ensure
        outra&.exec("SELECT pg_advisory_unlock(hashtextextended('waha_inbox:#{numero}', 0))")
        outra&.close
      end

      it 'sem o toque da pessoa, nada é refeito' do
        3.times { connection }
        conferir!

        expect(motor.chamadas).not_to include(:create_session)
      end

      it 'a faixa da lista mostra a caixa desconectada, com o caminho para reconectar (#3407)' do
        expect(status_para(admin)).to include('status' => 'disconnected', 'connected' => false,
                                              'reconnect_via' => Waha::Conexoes::QuemReconecta::GESTOR)
      end

      it 'o conector continua com o dono gravado, se ele ainda administra a conta' do
        dono = create(:user, account: account, role: :administrator)
        caixa.channel.update!(additional_attributes: atributos.merge('account_token_owner_user_id' => dono.id))
        reconnect
        expect(conector['config']).to include('accountToken' => dono.access_token.token)

        motor.apagar!(numero)
        dono.account_users.find_by!(account: account).update!(role: :agent)
        reconnect
        expect(conector['config']).to include('accountToken' => admin.access_token.token)
        expect(atributos).to include('account_token_owner_user_id' => admin.id)
      end

      it 'quem pede só gerencia caixas: o conector leva o token de um administrador' do
        gestor = create(:user, account: account, role: :agent)
        funcao = create(:custom_role, account: account, permissions: ['inbox_manage'])
        gestor.account_users.find_by!(account: account).update!(custom_role: funcao)
        admin
        post "#{base}/reconnect", headers: gestor.create_new_auth_token, as: :json

        expect(response).to have_http_status(:success)
        expect(conector['config']).to include('accountToken' => admin.access_token.token)
        expect(aberta(caixa).reconectada_por).to eq(gestor)
      end

      it 'outra pessoa já refez e conectou: o pedido da tela antiga não derruba a conexão nova' do
        reconnect
        motor.ler_qr!(numero, numero)

        expect(reconnect(only_if_out: true)).to eq('status' => 'connecting')
        expect(motor.status(numero)).to eq('WORKING')
        expect(connection).to include('connected' => true)
      end

      it 'um membro estava reconectando quando a sessão sumiu: o conector novo já nasce ligado, e o QR Code aparece' do
        Waha::Conexao.aberta_da(caixa).update!(conector_desligado_em: Time.current)
        reconnect(only_if_out: true)

        expect(aberta(caixa).conector_desligado_em).to be_nil
        expect(connection).to include('status' => 'awaiting_scan', 'qr' => "qr-de-#{numero}")
      end

      it 'o motor disse uma vez que a sessão sumiu, e ela está lá: nada é refeito, e o conector desligado volta no pedido seguinte' do
        reconnect
        conector['enabled'] = false
        Waha::Conexao.aberta_da(caixa).update!(conector_desligado_em: Time.current)
        respostas = [Waha::Client::NotFound.new('x', status: 404)]
        allow(motor).to receive(:get_session).and_wrap_original do |original, *args, **opcoes|
          erro = respostas.shift
          erro ? raise(erro) : original.call(*args, **opcoes)
        end

        expect { reconnect(only_if_out: true) }.not_to(change { motor.chamadas.count(:create_session) })
        expect(aberta(caixa).conector_desligado_em).to be_present

        reconnect(only_if_out: true)
        expect(conector).to include('enabled' => true)
        expect(aberta(caixa).conector_desligado_em).to be_nil
      end

      it 'sobra de uma criação que falhou: refeita, a caixa deixa de ser pendente' do
        caixa.channel.update!(additional_attributes: atributos.merge('provisioning_pending' => true))
        reconnect

        expect(atributos).not_to have_key('provisioning_pending')
      end

      it 'outra caixa da conta usa a mesma sessão: não refaz, e a tela leva à outra caixa' do
        irma = create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => numero }).inbox

        expect(reconnect).to eq('error' => 'connector_mismatch', 'reason' => 'same_account',
                                'other_inbox' => { 'id' => irma.id, 'name' => irma.name })
        expect(motor.chamadas).not_to include(:create_session)
      end

      it 'recebe ou ignora grupos conforme a permissão da conta' do
        reconnect
        expect(motor.configs[numero][:ignore]).to include(groups: true)

        Waha::GruposDaConta.ligar!(account)
        motor.apagar!(numero)
        reconnect
        expect(motor.configs[numero][:ignore]).to include(groups: false)
      end

      it 'o número é de uma caixa de outra conta: não refaz, e a tela diz o passo sem dizer qual caixa é' do
        create(:channel_api, account: create(:account), additional_attributes: { 'provider' => 'waha', 'session' => numero })

        expect(reconnect).to eq('error' => 'connector_mismatch', 'reason' => 'other_account')
        expect(motor.chamadas).not_to include(:create_session)
      end

      # #3407 E5 e E8: o refazer usa o nome de sessão gravado na caixa, seja um fixo, um número de outro país ou um nome que não é número.
      %w[loja-centro 551135551234 351912345678].each do |sessao|
        context "with the session #{sessao}" do
          let(:numero) { sessao }
          let(:caixa) { caixa_waha(account, numero: sessao) }

          it 'refaz a mesma caixa e traz o QR Code' do
            expect { expect(reconnect).to eq('status' => 'connecting') }.not_to change(Inbox, :count)
            expect(connection).to include('status' => 'awaiting_scan', 'qr' => "qr-de-#{sessao}")
            expect(conector).to include('session' => sessao, 'enabled' => true)
          end
        end
      end

      it 'falha ao refazer: a caixa fica como estava, e a tela diz para tentar de novo' do
        caixa.channel.update!(webhook_url: 'https://antigo.example/webhooks', additional_attributes: atributos.except('app_id'))
        antes = caixa.channel.reload.slice(:webhook_url, :additional_attributes)
        allow(motor).to receive(:create_session).and_raise(Waha::Client::Error.new('x', status: 422))

        expect(reconnect).to eq('error' => 'reconnect_failed')
        expect(caixa.channel.reload.slice(:webhook_url, :additional_attributes)).to eq(antes)
        expect(Waha::Conexoes::Pedido.new(caixa.id).atual).to be_nil
      end
    end

    it 'a conferência passou do limite: a tela diz que não deu para ver, sem marcar a configuração como errada' do
      motor.mudar!(numero, 'SCAN_QR_CODE', login: nil) if caixa
      allow(motor).to receive(:list_apps).and_raise(Waha::Client::Timeout, 'x')

      expect(connection).to include('status' => 'unknown', 'connected' => false, 'qr' => nil)
      expect(response).to have_http_status(:success)
      post "#{base}/reconnect", headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body).to eq('error' => 'engine_unavailable')
      expect(motor.chamadas).not_to include(:logout_session)

      allow(motor).to receive(:list_apps).and_call_original
      expect(connection).to include('status' => 'awaiting_scan', 'qr' => "qr-de-#{numero}")
    end

    it 'toda conferência dentro de um pedido de tela tem o limite curto' do
      membro = membro_da(caixa)
      conferir!
      motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)
      connection
      post "#{base}/reconnect", headers: admin.create_new_auth_token, as: :json
      Waha::Conexoes::Pedido.new(caixa.id).encerrar!
      post "/api/v1/accounts/#{account.id}/waha_member_connections/#{caixa.id}/reconnect", headers: membro.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
      expect(motor.limites).to eq([{ timeout: 3, max_retries: 0 }] * 4)
    end

    it 'motor sem resposta: a tela, a faixa e outra pessoa usam a mesma resposta; o toque no botão pergunta de novo (#3388)' do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      membro = membro_da(caixa)
      motor.fora = true
      2.times { expect([connection, status_para(admin), status_para(membro)].pluck('status')).to eq(%w[unknown] * 3) }
      expect(motor.chamadas).to eq([:list_apps, :get_session])

      motor.fora = false
      expect(connection['status']).to eq('unknown')
      post "#{base}/reconnect", params: { only_if_out: true }, headers: admin.create_new_auth_token, as: :json
      expect(connection).to include('status' => 'connected', 'connected' => true)
      expect(motor.chamadas).not_to include(:logout_session, :restart_session)
    end

    it 'motor sem resposta, e a sessão sumiu: a resposta guardada sai quando a conexão é refeita (#3388)' do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      caixa
      motor.fora = true
      2.times { connection }
      expect(status_para(admin)['status']).to eq('unknown')

      motor.fora = false
      motor.apagar!(numero)
      post "#{base}/reconnect", params: { only_if_out: true }, headers: admin.create_new_auth_token, as: :json
      expect(connection).to include('status' => 'awaiting_scan', 'session_missing' => false, 'qr' => "qr-de-#{numero}")
      expect(status_para(admin)['status']).to eq('awaiting_scan')
    end

    it 'a sessão que sumiu não fica guardada como falta de resposta (#3388)' do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      caixa
      motor.apagar!(numero)

      2.times { expect(connection).to include('status' => 'disconnected', 'session_missing' => true) }
      expect(status_para(admin)).to include('status' => 'disconnected', 'connected' => false)
      expect(connection).to include('status' => 'disconnected', 'session_missing' => true)
    end

    it 'a tela aberta confere a sessão uma vez, e não a cada consulta; a faixa da lista não confere' do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      caixa
      status_para(admin)
      expect(motor.chamadas).not_to include(:list_apps)

      3.times { connection }
      expect(motor.chamadas.count(:list_apps)).to eq(1)
    end

    it 'a lista de caixas diz qual WhatsApp caiu, e desde quando' do
      caixa
      caiu = 1.hour.ago.change(usec: 0)
      get "/api/v1/accounts/#{account.id}/inboxes", headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body['payload'].sole).to include('waha_desconectada' => false)

      Waha::Conexao.aberta_da(caixa).update!(conectada_em: 2.hours.ago, caiu_em: caiu, confirmada_em: Time.current)
      get "/api/v1/accounts/#{account.id}/inboxes", headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body['payload'].sole).to include('waha_desconectada' => true, 'waha_desconectada_desde' => caiu.to_i)
    end
  end

  # #3407 frente D: "Pedir ajuda" avisa a nossa equipe por e-mail, na criação e na conexão.
  describe 'pedir ajuda à equipe (#3407 frente D)' do
    include_context 'with motor do whatsapp'

    let(:numero) { '5511900000001' }
    let(:caixa) { caixa_waha(account) }
    let(:base) { "/api/v1/accounts/#{account.id}/waha_inboxes" }
    let(:configurado) { { WHATSAPP_CONNECTION_HELP_EMAIL: 'equipe@exemplo.test', SMTP_ADDRESS: 'smtp.exemplo.test' } }

    before do
      ActionMailer::Base.deliveries.clear
      Redis::Alfred.delete("waha:pedido_de_ajuda:hora:#{account.id}")
      %w[other_account outside].each { |caso| Redis::Alfred.delete(Waha::Conexoes::PedidoDeAjuda.chave(account, numero, caso)) }
    end

    def pedir(caminho, params, pessoa = admin)
      post "#{base}/#{caminho}", params: params, headers: pessoa.create_new_auth_token, as: :json
      response.parsed_body
    end

    def em_outra_conta!
      create(:channel_api, account: create(:account), additional_attributes: { 'provider' => 'waha', 'session' => numero })
    end

    it 'na criação: avisa uma vez, e o segundo toque diz que já avisou' do
      em_outra_conta!

      with_modified_env(**configurado) do
        expect(pedir('creation_help', { phone: "+#{numero}", reason: 'other_account' })).to eq('status' => 'sent')
        expect(pedir('creation_help', { phone: numero, reason: 'other_account' })).to eq('status' => 'already_sent')
      end
      expect(ActionMailer::Base.deliveries.size).to eq(1)
    end

    it 'na conexão: avisa com a caixa, e a tela reaberta sabe que a equipe já foi avisada' do
      caixa
      motor.apps["app_#{numero}"]['config']['url'] = 'https://outro-sistema.example'
      motor.apps["app_#{numero}"]['config'].delete('inboxIdentifier')

      get "#{base}/#{caixa.id}/connection", headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body).to include('status' => 'blocked', 'reason' => 'outside')
      expect(response.parsed_body).not_to have_key('help_sent')

      with_modified_env(**configurado) { expect(pedir("#{caixa.id}/help", { reason: 'outside' })).to eq('status' => 'sent') }
      expect(ActionMailer::Base.deliveries.sole.body.to_s).to include(caixa.name)

      get "#{base}/#{caixa.id}/connection", headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body).to include('status' => 'blocked', 'reason' => 'outside', 'help_sent' => true)
    end

    it 'o caso que o motor não confirma é recusado, sem e-mail' do
      with_modified_env(**configurado) do
        expect(pedir('creation_help', { phone: numero, reason: 'other_account' })).to eq('error' => 'invalid_help_request')
        expect(response).to have_http_status(:unprocessable_entity)
        expect(pedir('creation_help', { phone: numero, reason: 'same_account' })).to eq('error' => 'invalid_help_request')
      end
      expect(ActionMailer::Base.deliveries).to be_empty
    end

    it 'sem o endereço da equipe: responde para a tela abrir a Central de Ajuda' do
      with_modified_env(WHATSAPP_CONNECTION_HELP_EMAIL: nil) do
        expect(pedir('creation_help', { phone: numero, reason: 'other_account' })).to eq('status' => 'not_configured')
      end
    end

    it 'o envio falhou, ou o motor não respondeu na conferência: 503, e o próximo toque tenta de novo' do
      em_outra_conta!
      allow(Waha::PedidoDeAjudaMailer).to receive(:with).and_raise(Net::SMTPSyntaxError.new('bad recipient'))

      with_modified_env(**configurado) do
        expect(pedir('creation_help', { phone: numero, reason: 'other_account' })).to eq('error' => 'help_failed')
        expect(response).to have_http_status(:service_unavailable)

        motor.fora = true
        expect(pedir('creation_help', { phone: '5511900000009', reason: 'outside' })).to eq('error' => 'help_failed')
      end
      expect(Waha::Conexoes::PedidoDeAjuda.enviado?(account, numero, 'other_account')).to be(false)
    end

    it 'quem não pode criar nem gerenciar caixas não pede' do
      agente = create(:user, account: account, role: :agent)

      pedir('creation_help', { phone: numero, reason: 'outside' }, agente)
      expect(response).to have_http_status(:unauthorized)
      pedir("#{caixa.id}/help", { reason: 'outside' }, agente)
      expect(response).to have_http_status(:unauthorized)
    end
  end
end
