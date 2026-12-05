require 'rails_helper'

# #3326 — quem pode reconectar o WhatsApp da caixa sem ser administrador, um caso por linha da regra.
RSpec.describe 'Reconexão pelo membro da caixa', type: :request do
  include_context 'with motor do whatsapp'

  let(:account) { create(:account) }
  let(:numero) { '5511900000001' }
  let(:caixa) { caixa_waha(account) }
  let(:membro) { membro_da(caixa) }

  def pedir(pessoa, inbox: caixa)
    post "/api/v1/accounts/#{account.id}/waha_member_connections/#{inbox.id}/reconnect", headers: pessoa.create_new_auth_token, as: :json
    response.status
  end

  def ver(pessoa, inbox: caixa)
    get "/api/v1/accounts/#{account.id}/waha_member_connections/#{inbox.id}/connection", headers: pessoa.create_new_auth_token, as: :json
    response.status
  end

  def cair!(status = 'STOPPED', **login)
    caixa
    conferir!
    motor.mudar!(numero, status, **login)
  end

  it 'membro com a caixa caída: reconecta' do
    cair!

    expect([ver(membro), pedir(membro)]).to eq([200, 200])
    expect(response.parsed_body).to eq('status' => 'connecting')
    expect(motor.status(numero)).to eq('WORKING')
  end

  it 'membro com a caixa conectada: vê que está conectada, e não desfaz a conexão' do
    membro
    conferir!
    expect(ver(membro)).to eq(200)
    expect(response.parsed_body).to eq('status' => 'connected', 'connected' => true, 'phone' => numero, 'qr' => nil, 'wrong_phone' => false)

    expect(pedir(membro)).to eq(422)
    expect(response.parsed_body).to eq('error' => 'already_connected')
    expect(motor.chamadas).not_to include(:logout_session)
  end

  it 'membro em caixa nova, esperando o primeiro QR Code: não' do
    caixa
    motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)
    conferir!
    integracao = create(:contact, account: account, identifier: Waha::IntegracaoDoConector::IDENTIFIER)
    create(:message, account: account, inbox: caixa, message_type: :incoming,
                     conversation: create(:conversation, account: account, inbox: caixa, contact: integracao))

    expect([ver(membro), pedir(membro)]).to eq([401, 401])
  end

  it 'caixa que já recebeu mensagem de cliente antes desta entrega conta como caixa que funcionou' do
    caixa
    motor.mudar!(numero, 'STOPPED')
    create(:message, account: account, inbox: caixa, message_type: :incoming, conversation: create(:conversation, account: account, inbox: caixa))

    expect(pedir(membro)).to eq(200)
  end

  it 'quem não é membro da caixa: não' do
    cair!
    create(:inbox_member, inbox: create(:inbox, account: account), user: (de_fora = create(:user, account: account, role: :agent)))

    expect([ver(de_fora), pedir(de_fora)]).to eq([401, 401])
    expect(motor.chamadas).not_to include(:start_session)
  end

  it 'membro de outra conta: a caixa nem é achada' do
    cair!
    expect(ver(membro, inbox: caixa_waha(create(:account), numero: '5511900000002'))).to eq(404)
  end

  it 'administrador que não é membro usa o caminho dele, que não muda' do
    cair!
    admin = create(:user, account: account, role: :administrator)
    expect(pedir(admin)).to eq(401)

    post "/api/v1/accounts/#{account.id}/waha_inboxes/#{caixa.id}/reconnect", headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:success)
  end

  it 'outro celular lê o QR Code: é desconectado, e a tela recebe o número da caixa' do
    cair!('SCAN_QR_CODE', login: nil)
    pedir(membro)
    motor.ler_qr!(numero, '5521911112222')
    Waha::Conexoes::AcompanharReconexaoJob.perform_now(caixa.id, Waha::Conexoes::Pedido.new(caixa.id).atual['id'])
    ver(membro)

    expect(response.parsed_body).to include('connected' => false, 'wrong_phone' => true, 'phone' => numero)
    expect(response.body).not_to include('5521911112222')
  end

  describe 'a sessão não existe mais no motor (#3407)' do
    let!(:admin) { create(:user, account: account, role: :administrator) }

    def avancar!
      Waha::Conexoes::AcompanharReconexaoJob.perform_now(caixa.id, Waha::Conexoes::Pedido.new(caixa.id).atual['id'])
    end

    before do
      cair!
      membro
      motor.apagar!(numero)
    end

    it 'a tela mostra a caixa desconectada; o pedido refaz a mesma caixa e traz o QR Code com o conector desligado' do
      ver(membro)
      expect(response.parsed_body).to include('status' => 'disconnected', 'session_missing' => true, 'qr' => nil)

      expect { expect(pedir(membro)).to eq(200) }.not_to change(Inbox, :count)
      ver(membro)
      expect(response.parsed_body).to include('status' => 'awaiting_scan', 'qr' => "qr-de-#{numero}")
      expect(motor.ligado?("app_#{numero}")).to be(false)

      motor.ler_qr!(numero, numero)
      avancar!
      expect(motor.ligado?("app_#{numero}")).to be(true)
    end

    it 'o pedido já estava no QR Code quando a sessão sumiu: o conector refeito é desligado antes do código novo' do
      motor.criar!(numero, status: 'SCAN_QR_CODE', login: nil)
      motor.criar_app!("app_#{numero}", numero, caixa)
      pedir(membro)
      expect(motor.ligado?("app_#{numero}")).to be(false)

      motor.apagar!(numero)
      expect(pedir(membro)).to eq(200)
      ver(membro)
      expect(response.parsed_body).to include('status' => 'awaiting_scan', 'qr' => "qr-de-#{numero}")
      expect(motor.ligado?("app_#{numero}")).to be(false)
    end

    it 'o conector refeito é o da mesma caixa, com o token de um administrador, nunca o do membro' do
      pedir(membro)

      expect(motor.apps["app_#{numero}"]['config']).to include('inboxId' => caixa.id, 'accountToken' => admin.access_token.token)
    end

    it 'outro celular lê o QR Code da sessão refeita: é desconectado, e o conector continua desligado' do
      pedir(membro)
      motor.ler_qr!(numero, '5521911112222')
      avancar!
      ver(membro)

      expect(response.parsed_body).to include('connected' => false, 'wrong_phone' => true, 'phone' => numero)
      expect(motor.ligado?("app_#{numero}")).to be(false)
    end
  end

  it 'o conector registrado na caixa não é o dela: recusa com o motivo, sem mexer na sessão (#3349)' do
    cair!
    motor.apps["app_#{numero}"]['config']['accountId'] = 0

    expect(pedir(membro)).to eq(422)
    expect(response.parsed_body).to eq('error' => 'connector_mismatch')
    expect(motor.status(numero)).to eq('STOPPED')
  end

  it 'motor sem resposta: recusa, e a tela sabe que não deu para ver' do
    cair!
    membro
    motor.fora = true

    expect(pedir(membro)).to eq(422)
    expect(response.parsed_body).to eq('error' => 'engine_unavailable')
    ver(membro)
    expect(response.parsed_body['status']).to eq('unknown')
  end

  it 'a tela lê o estado com o limite curto; sem resposta, só pergunta de novo depois de alguns segundos ou de um toque (#3388)' do
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    cair!
    allow(motor).to receive(:get_session).and_raise(Waha::Client::Timeout, 'x')
    2.times { ver(membro) }
    expect(response.parsed_body['status']).to eq('unknown')
    expect(motor).to have_received(:get_session).with(numero, timeout: 5, max_retries: 0).once

    allow(motor).to receive(:get_session).and_call_original
    expect(pedir(membro)).to eq(200)
    ver(membro)
    expect(response.parsed_body['status']).not_to eq('unknown')
  end

  describe 'código para conectar sem o QR Code (#3407 E13)' do
    def codigo(pessoa)
      post "/api/v1/accounts/#{account.id}/waha_member_connections/#{caixa.id}/request_code", headers: pessoa.create_new_auth_token,
                                                                                              as: :json
      response.parsed_body
    end

    it 'só com o QR Code do próprio pedido na tela' do
      cair!('SCAN_QR_CODE', login: nil)
      membro
      expect(codigo(membro)).to eq('error' => 'not_awaiting_scan')

      pedir(membro)
      expect(codigo(membro)).to eq('code' => 'COD-0001')
    end

    it 'quem gerencia está conectando: o membro não gera código por cima' do
      cair!('SCAN_QR_CODE', login: nil)
      membro
      Waha::Conexoes::PorQuemGerencia.new(caixa).reconectar!(create(:user, account: account, role: :administrator))

      expect(codigo(membro)).to eq('error' => 'not_awaiting_scan')
      expect(motor.chamadas).not_to include(:request_pairing_code)
    end
  end

  it 'caixa API comum e caixa do WhatsApp oficial (a do Híbrido): não' do
    comum = create(:channel_api, account: account).inbox
    oficial = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
    [comum, oficial].each do |inbox|
      create(:inbox_member, user: membro, inbox: inbox)
      create(:message, account: account, inbox: inbox, message_type: :incoming, conversation: create(:conversation, account: account, inbox: inbox))

      expect(pedir(membro, inbox: inbox)).to eq(401)
    end
  end

  it 'duas caixas na mesma sessão: não, porque o conector da outra continuaria ligado' do
    cair!
    create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => numero, 'app_id' => 'app_dois' })

    expect(pedir(membro)).to eq(401)
  end

  it 'quem gerencia trocou o número da caixa: não, porque o sistema não sabe mais qual é o celular certo' do
    caixa
    motor.mudar!(numero, 'WORKING', login: '5521911112222')
    conferir!
    motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)

    expect([ver(membro), pedir(membro)]).to eq([401, 401])
  end

  it 'caixa antiga sem o conector registrado: não' do
    cair!
    caixa.channel.update!(additional_attributes: caixa.channel.additional_attributes.except('app_id'))

    expect(pedir(membro)).to eq(401)
  end

  it 'a regra só vale nas contas liberadas: vazia, nenhuma' do
    cair!
    with_modified_env(WAHA_RECONEXAO_DO_MEMBRO_CONTAS: nil) { expect(pedir(membro)).to eq(401) }
    with_modified_env(WAHA_RECONEXAO_DO_MEMBRO_CONTAS: (account.id + 1).to_s) { expect(pedir(membro)).to eq(401) }
    with_modified_env(WAHA_RECONEXAO_DO_MEMBRO_CONTAS: "0, #{account.id}") { expect(pedir(membro)).to eq(200) }
  end

  it 'o membro não ganha criar, configurar, apagar nem o QR Code da tela de quem gerencia' do
    cair!
    base = "/api/v1/accounts/#{account.id}"
    cabecalho = membro.create_new_auth_token
    [[:post, "#{base}/waha_inboxes"], [:get, "#{base}/waha_inboxes/#{caixa.id}/connection"], [:post, "#{base}/waha_inboxes/#{caixa.id}/reconnect"],
     [:patch, "#{base}/inboxes/#{caixa.id}"], [:delete, "#{base}/inboxes/#{caixa.id}"]].each do |metodo, caminho|
      send(metodo, caminho, headers: cabecalho, as: :json)
      expect([caminho, response.status]).to eq([caminho, 401])
    end
  end
end
