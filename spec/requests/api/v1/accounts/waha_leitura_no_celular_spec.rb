require 'rails_helper'

# #2246 na caixa do WhatsApp API: o celular do negócio leu a mensagem do cliente. O conector manda o número do aparelho
# no PATCH da mensagem (`c2y_read_on_device`), e o "visto" do agente anda até ela.
RSpec.describe 'Leitura no celular na caixa do WhatsApp API', :aggregate_failures, type: :request do
  let(:account) { create(:account) }
  let(:dono) { create(:user, account: account, role: :administrator) }
  let(:motor) { 'https://waha.example/' }
  let(:canal) do
    create(:channel_api, account: account, webhook_url: "#{motor}webhooks/chatwoot/s1/app_teste",
                         additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'account_token_owner_user_id' => dono.id })
  end
  let(:caixa) { canal.inbox }
  let(:inicio) { Time.zone.parse('2026-12-03 10:00:00') }
  let(:conversa) { create(:conversation, account: account, inbox: caixa, agent_last_seen_at: inicio - 1.hour) }
  let(:memoria) { ActiveSupport::Cache::MemoryStore.new }

  around { |example| with_modified_env(WAHA_RICH_NATIVE_ENGINES: motor) { example.run } }

  before do
    allow(Rails).to receive(:cache).and_return(memoria)
    allow(OnlineStatusTracker).to receive(:get_available_users).and_return({})
    account.enable_features!(ConversaCanal::VistaNoCelular::FLAG, Waha::RichNative::FLAG)
    motor_declara('device_read' => true)
    Redis::Alfred.delete(ConversaCanal::LeituraDoSistema.chave(conversa))
  end

  after { Redis::Alfred.delete(ConversaCanal::LeituraDoSistema.chave(conversa)) }

  def motor_declara(autonomia)
    stub_request(:get, "#{motor}api/server/version")
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: { autonomia: autonomia }.to_json)
    Waha::EngineCapabilities.refresh!(motor)
  end

  def mensagem(segundos, tipo: :incoming, **atributos)
    travel_to(inicio + segundos) do
      create(:message, account: account, inbox: caixa, conversation: conversa, message_type: tipo, **atributos)
    end
  end

  def avisar(lida, aparelho: '0', headers: dono.create_new_auth_token)
    patch "/api/v1/accounts/#{account.id}/conversations/#{conversa.display_id}/messages/#{lida.id}",
          params: { c2y_read_on_device: aparelho }, headers: headers, as: :json
  end

  def nao_lidas
    conversa.reload.unread_incoming_messages.count
  end

  it 'apaga a bolinha até a mensagem lida, e a que chegou depois continua não lida' do
    mensagem(0)
    lida = mensagem(5)
    mensagem(9)
    expect(nao_lidas).to eq(3)

    avisar(lida)

    expect(response).to have_http_status(:success)
    expect(nao_lidas).to eq(1)
  end

  it 'vale com o token de API do dono, como o conector chama' do
    avisar(mensagem(0), headers: { api_access_token: dono.access_token.token })

    expect(response).to have_http_status(:success)
    expect(nao_lidas).to eq(0)
  end

  it 'não mexe na mensagem nem no sino de ninguém' do
    lida = mensagem(0)
    antes = lida.reload.attributes
    aviso = create(:notification, account: account, user: dono, primary_actor: conversa, read_at: nil)

    avisar(lida)

    expect(nao_lidas).to eq(0)
    expect(lida.reload.attributes).to eq(antes)
    expect(aviso.reload.read_at).to be_nil
  end

  it 'avisa a lista só quando o visto anda' do
    lida = mensagem(0)
    allow(ConversaCanal::VistaAoResponder).to receive(:avisar).and_call_original

    2.times { avisar(lida) }

    expect(ConversaCanal::VistaAoResponder).to have_received(:avisar).once
  end

  it 'nunca volta o visto mais novo do painel' do
    antiga = mensagem(0)
    mensagem(5)
    visto = inicio + 1.minute
    conversa.update!(agent_last_seen_at: visto)

    avisar(antiga)

    expect(conversa.reload.agent_last_seen_at).to eq(visto)
  end

  it 'só o celular principal conta; aparelho vinculado e valor fora do formato não' do
    lida = mensagem(0)

    ['42', '1', '-1', '65536', 'celular', '0x0', { 'a' => '0' }, ['0']].each do |aparelho|
      avisar(lida, aparelho: aparelho)
      expect(response).to have_http_status(:success)
      expect(nao_lidas).to eq(1)
    end
  end

  it 'não conta sem a chave da conta' do
    account.disable_features!(ConversaCanal::VistaNoCelular::FLAG)

    avisar(mensagem(0))

    expect(response).to have_http_status(:success)
    expect(nao_lidas).to eq(1)
  end

  it 'não conta quando o conector da caixa não declara a capacidade' do
    lida = mensagem(0)

    motor_declara('reactions' => true)
    avisar(lida)
    expect(nao_lidas).to eq(1)

    motor_declara('device_read' => 'sim')
    avisar(lida)
    expect(nao_lidas).to eq(1)
  end

  it 'não conta quando quem chama não é o conector da caixa' do
    lida = mensagem(0)
    agente = create(:user, account: account, role: :agent)
    create(:inbox_member, user: agente, inbox: caixa)
    outro_admin = create(:user, account: account, role: :administrator)

    [agente, outro_admin].each do |pessoa|
      avisar(lida, headers: pessoa.create_new_auth_token)
      expect(response).to have_http_status(:success)
      expect(nao_lidas).to eq(1)
    end
  end

  it 'o robô da caixa não tem acesso a esse pedido' do
    lida = mensagem(0)
    robo = create(:agent_bot, account: account)
    create(:agent_bot_inbox, inbox: caixa, agent_bot: robo)

    avisar(lida, headers: { api_access_token: robo.access_token.token })

    expect(response).to have_http_status(:unauthorized)
    expect(nao_lidas).to eq(1)
  end

  it 'sem o dono do token gravado na caixa não conta, com a mensagem rica ligada ou desligada' do
    lida = mensagem(0)
    canal.update!(additional_attributes: canal.additional_attributes.except('account_token_owner_user_id'))

    avisar(lida)
    expect(nao_lidas).to eq(1)

    account.disable_features!(Waha::RichNative::FLAG)
    avisar(lida)
    expect(response).to have_http_status(:success)
    expect(nao_lidas).to eq(1)
  end

  it 'não conta numa caixa API que não é do WhatsApp API' do
    lida = mensagem(0)
    canal.update!(additional_attributes: canal.additional_attributes.except('provider'))

    avisar(lida)

    expect(nao_lidas).to eq(1)
  end

  it 'mensagem nossa não é leitura, e o robô respondendo deixa a bolinha' do
    mensagem(0)
    resposta = mensagem(2, tipo: :outgoing, sender: create(:agent_bot, account: account))

    avisar(resposta)

    expect(nao_lidas).to eq(1)
  end

  it 'a mais nova está no painel como nota ou atividade: vale a última recebida antes dela' do
    mensagem(0)
    nota = mensagem(2, tipo: :outgoing, sender: dono, private: true)
    mensagem(4)
    atividade = mensagem(6, tipo: :activity)
    mensagem(8)

    avisar(nota)
    expect(nao_lidas).to eq(2)

    avisar(atividade)
    expect(nao_lidas).to eq(1)
  end

  it 'nota sem nenhuma recebida antes não mexe no visto' do
    nota = mensagem(0, tipo: :outgoing, sender: dono, private: true)
    mensagem(5)

    avisar(nota)

    expect(response).to have_http_status(:success)
    expect(nao_lidas).to eq(1)
  end

  it 'não conta a mensagem que o próprio sistema já marcou como lida no canal, e conta a que chegou depois' do
    coberta = mensagem(0)
    ConversaCanal::LeituraDoSistema.registrar(conversa, ate: coberta.created_at)
    avisar(coberta)
    expect(nao_lidas).to eq(1)

    avisar(mensagem(5))
    expect(nao_lidas).to eq(0)
  end

  it 'o status que o conector já manda continua igual, sem mexer no visto' do
    mensagem(0)
    enviada = mensagem(1, tipo: :outgoing, sender: dono, content_attributes: { external_echo: true })

    patch "/api/v1/accounts/#{account.id}/conversations/#{conversa.display_id}/messages/#{enviada.id}",
          params: { status: 'read' }, headers: dono.create_new_auth_token, as: :json

    expect(enviada.reload.status).to eq('read')
    expect(nao_lidas).to eq(1)
  end

  it 'deixa no log o motivo e o número do aparelho, sem telefone' do
    linhas = []
    allow(Rails.logger).to receive(:info) { |linha = nil, &bloco| linhas << (linha || bloco&.call).to_s }

    avisar(mensagem(0))
    avisar(mensagem(5), aparelho: '5511999990000@s.whatsapp.net')
    avisar(mensagem(9), aparelho: '5511999990000')

    expect(linhas.select { |linha| linha.include?('leitura_no_celular]') }).to eq(
      ["[waha][leitura_no_celular] inbox=#{caixa.id} motivo=andou aparelho=0",
       "[waha][leitura_no_celular] inbox=#{caixa.id} motivo=aparelho_vinculado aparelho=-",
       "[waha][leitura_no_celular] inbox=#{caixa.id} motivo=aparelho_vinculado aparelho=-"]
    )
  end
end
