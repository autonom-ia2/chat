require 'rails_helper'

# Quem recebeu a caixa por convite conecta e reconecta o WhatsApp dela.
RSpec.describe 'Conexão da caixa recebida por convite', type: :request do
  include_context 'with motor do whatsapp'

  let(:account) { create(:account) }
  let(:numero) { '5511900000001' }
  let(:caixa) { caixa_waha(account) }
  let(:convidado) { membro_da(caixa) }

  before { convidar!(convidado) }

  def convidar!(pessoa)
    canal = caixa.channel
    canal.update!(additional_attributes: canal.additional_attributes.merge(
      'autonomia_invite_connection' => { 'user_id' => pessoa.id, 'status' => 'pending' }
    ))
  end

  def chamar(metodo, acao, pessoa: convidado, params: nil)
    send(metodo, "/api/v1/accounts/#{account.id}/autonomia/invite_connection/#{caixa.id}/#{acao}",
         params: params, headers: pessoa.create_new_auth_token, as: :json)
    response.parsed_body
  end

  it 'mostra o QR Code da caixa e marca o convite quando conecta' do
    motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)
    expect(chamar(:get, :connection)).to include('status' => 'awaiting_scan', 'connected' => false, 'qr' => "qr-de-#{numero}")

    motor.ler_qr!(numero, numero)
    expect(chamar(:get, :connection)).to include('status' => 'connected', 'connected' => true, 'phone' => numero, 'qr' => nil, 'wrong_phone' => false)
    expect(caixa.channel.reload.additional_attributes['autonomia_invite_connection']).to include('status' => 'connected')
  end

  # Fora de SCAN_QR_CODE o motor segura o pedido do QR Code por até 10 s, e a tela repete a consulta.
  { 'FAILED' => 'failed', 'STARTING' => 'connecting', 'STOPPED' => 'disconnected' }.each do |no_motor, estado|
    it "não pede o QR Code com a sessão em #{no_motor}" do
      motor.mudar!(numero, no_motor)

      expect(chamar(:get, :connection)).to include('status' => estado, 'qr' => nil)
      expect(motor.chamadas).not_to include(:qr_value)
    end
  end

  describe 'sessão que não existe mais no motor (#3407)' do
    let!(:admin) { create(:user, account: account, role: :administrator) }

    before { motor.apagar!(numero) }

    [nil, { only_if_out: true }].each do |params|
      it "a tela mostra a caixa desconectada, e o botão traz o QR Code da mesma caixa (#{params || 'botão comum'})" do
        expect(chamar(:get, :connection)).to include('status' => 'disconnected', 'session_missing' => true, 'qr' => nil)

        expect { expect(chamar(:post, :reconnect, params: params)).to eq('status' => 'connecting') }.not_to change(Inbox, :count)
        expect(chamar(:get, :connection)).to include('status' => 'awaiting_scan', 'session_missing' => false, 'qr' => "qr-de-#{numero}")

        motor.ler_qr!(numero, numero)
        expect(chamar(:get, :connection)).to include('connected' => true, 'wrong_phone' => false)
      end
    end

    it 'o conector refeito leva o token de um administrador, nunca o de quem recebeu o convite' do
      chamar(:post, :reconnect)

      expect(motor.apps["app_#{numero}"]['config']).to include('inboxId' => caixa.id, 'accountToken' => admin.access_token.token)
    end
  end

  it 'reconecta desfazendo o login, e reinicia quando o logout falha' do
    expect(chamar(:post, :reconnect)).to eq('status' => 'connecting')
    expect(motor.chamadas).to include(:logout_session)
    expect(motor.chamadas).not_to include(:start_session)

    allow(motor).to receive(:logout_session).and_raise(Waha::Client::Error, 'x')
    chamar(:post, :reconnect)
    expect(motor.chamadas).to include(:restart_session)
  end

  describe 'sem ver o estado da caixa (#3390)' do
    def pedir!
      chamar(:post, :reconnect, params: { only_if_out: true })
    end

    it 'conectada: só é consultada, e nada muda no motor' do
      expect(pedir!).to eq('status' => 'connecting')
      expect(motor.chamadas).to eq([:list_apps, :get_session])
    end

    it 'parada com o login bom: volta conectada, sem QR Code' do
      motor.mudar!(numero, 'STOPPED')
      pedir!

      expect(chamar(:get, :connection)).to include('connected' => true, 'phone' => numero)
      expect(motor.chamadas).not_to include(:logout_session)
    end

    it 'presa num estado que o painel não conhece: volta com o QR Code' do
      motor.mudar!(numero, 'PASSKEY_REQUIRED', login: nil)
      pedir!

      expect(chamar(:get, :connection)).to include('status' => 'awaiting_scan', 'qr' => "qr-de-#{numero}")
    end

    it 'com o conector desligado, o login que um membro trocava não foi conferido e não fica' do
      motor.mudar!(numero, 'STOPPED', login: '5521911112222')
      motor.apps["app_#{numero}"]['enabled'] = false
      Waha::Conexao.aberta_da(caixa).update!(conector_desligado_em: Time.current)
      pedir!

      expect(motor.ligado?("app_#{numero}")).to be(true)
      expect(chamar(:get, :connection)).to include('status' => 'awaiting_scan')
    end
  end

  it 'reconecta inclusive com a sessão parada (#3326)' do
    motor.mudar!(numero, 'STOPPED')
    chamar(:post, :reconnect)

    expect(motor.status(numero)).to eq('SCAN_QR_CODE')
    expect(chamar(:get, :connection)).to include('status' => 'awaiting_scan', 'qr' => "qr-de-#{numero}")
  end

  it 'outro número: só avisa, sem desconectar (#3326)' do
    motor.mudar!(numero, 'WORKING', login: '5521911112222')

    expect(chamar(:get, :connection)).to include('connected' => true, 'wrong_phone' => true, 'inbox_phone' => numero)
    expect(motor.chamadas).not_to include(:logout_session)
  end

  it 'o conector que ficou desligado volta antes do QR Code; sem isso, não há QR Code (#3326)' do
    motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)
    motor.apps["app_#{numero}"]['enabled'] = false
    Waha::Conexao.aberta_da(caixa).update!(conector_desligado_em: Time.current)
    expect(chamar(:get, :connection)).to include('status' => 'disconnected', 'qr' => nil)

    motor.app_nao_grava = true
    expect(chamar(:post, :reconnect)).to eq('error' => 'reconnect_failed')

    motor.app_nao_grava = false
    chamar(:post, :reconnect)
    expect(motor.ligado?("app_#{numero}")).to be(true)
    expect(chamar(:get, :connection)).to include('status' => 'awaiting_scan')
  end

  it 'configuração que não confere: a tela diz, sem QR Code e sem mexer na sessão, e o convite não fica como conectado (#3349)' do
    outra = caixa_waha(create(:account), numero: '5511900000002')
    motor.apps["app_#{numero}"]['config'].merge!('accountId' => outra.account_id, 'inboxId' => outra.id,
                                                 'inboxIdentifier' => outra.channel.identifier)

    expect(chamar(:get, :connection)).to include('status' => 'blocked', 'connected' => false, 'phone' => nil, 'qr' => nil,
                                                 'inbox' => include('name' => caixa.name))
    # #3407 frente D: diz que o número é de outra conta, sem dizer qual caixa é.
    recusa = { 'error' => 'connector_mismatch', 'reason' => 'other_account' }
    expect(chamar(:post, :reconnect)).to eq(recusa)
    expect(chamar(:post, :reconnect, params: { only_if_out: true })).to eq(recusa)
    expect(motor.chamadas.uniq).to eq([:list_apps])
    expect(caixa.channel.reload.additional_attributes['autonomia_invite_connection']).to include('status' => 'pending')
  end

  it 'a conferência passou do limite: a tela diz que não deu para ver, sem marcar a configuração como errada (#3349)' do
    allow(motor).to receive(:list_apps).and_raise(Waha::Client::Timeout, 'x')

    expect(chamar(:get, :connection)).to include('status' => 'unknown', 'qr' => nil, 'inbox' => include('name' => caixa.name))
    expect(chamar(:post, :reconnect)).to eq('error' => 'engine_unavailable')
  end

  it 'a tela lê o estado com o limite curto (#3388)' do
    allow(motor).to receive(:get_session).and_raise(Waha::Client::Timeout, 'x')

    expect(chamar(:get, :connection)).to include('status' => 'unknown', 'connected' => false, 'qr' => nil)
    expect(motor).to have_received(:get_session).with(numero, timeout: 5, max_retries: 0)
  end

  it 'outra pessoa não usa o convite' do
    chamar(:get, :connection, pessoa: create(:user, account: account, role: :agent))

    expect(response).to have_http_status(:not_found)
  end

  it 'o código para conectar sem o QR Code, só esperando a leitura (#3407 E13)' do
    expect(chamar(:post, :request_code)).to eq('error' => 'not_awaiting_scan')

    motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)
    expect(chamar(:post, :request_code)).to eq('code' => 'COD-0001')
  end

  it 'convite desfeito com a tela aberta: o código não sai, e a tela sabe que perdeu o acesso (#3407 E18)' do
    motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)
    convidar!(create(:user, account: account))

    chamar(:post, :request_code)
    expect(response).to have_http_status(:not_found)
    expect(motor.chamadas).not_to include(:request_pairing_code)
  end
end
