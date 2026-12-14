require 'rails_helper'

# #3451: a sessão que espera o IP da Webshare nunca liga, por nenhum caminho do cliente do motor.
RSpec.describe Waha::Client::SemIpNaoLiga do
  let(:config) { class_double(Waha::Config, api_url: 'https://waha.example', api_key: 'test-key') }
  let(:client) { Waha::Client.new(config: config) }
  let(:account) { create(:account) }
  let(:json) { { 'Content-Type' => 'application/json' } }

  def wait_for_ip!(session = '5511999999999')
    WhatsappProxy::Assignment.create!(session_name: session, account_id: account.id, pool: 'datacenter', assigned_at: Time.current)
  end

  def engine_status(status)
    stub_request(:get, 'https://waha.example/api/sessions/5511999999999')
      .to_return(status: 200, headers: json, body: { name: '5511999999999', status: status }.to_json)
  end

  around { |example| with_modified_env(WHATSAPP_PROXY_ENABLED: 'true') { example.run } }

  context 'when the session waits for an IP' do
    before { wait_for_ip! }

    it 'creates the session stopped' do
      request = stub_request(:post, 'https://waha.example/api/sessions')
                .with { |http| JSON.parse(http.body)['start'] == false }
                .to_return(status: 201, headers: json, body: { name: '5511999999999' }.to_json)

      client.create_session('5511999999999', start: true, config: {})

      expect(request).to have_been_requested.once
    end

    it 'does not start it' do
      start = stub_request(:post, 'https://waha.example/api/sessions/5511999999999/start')

      log = capture_log { expect(client.start_session('5511999999999')).to be_nil }

      expect(start).not_to have_been_requested
      expect(log).to include('session=***9999 espera IP da Webshare')
      expect(log).not_to include('5511999999999')
    end

    it 'does not restart it while stopped, nor when the engine does not answer' do
      restart = stub_request(:post, 'https://waha.example/api/sessions/5511999999999/restart')

      engine_status('STOPPED')
      client.restart_session('5511999999999')
      stub_request(:get, 'https://waha.example/api/sessions/5511999999999').to_return(status: 503)
      client.restart_session('5511999999999')

      expect(restart).not_to have_been_requested
    end

    it 'restarts a session that was already running before #3451 (born without proxy)' do
      engine_status('FAILED')
      restart = stub_request(:post, 'https://waha.example/api/sessions/5511999999999/restart')
                .to_return(status: 201, headers: json, body: {}.to_json)

      client.restart_session('5511999999999')

      expect(restart).to have_been_requested.once
    end
  end

  it 'keeps waiting while the IP the reconciliation gave is not in the engine yet' do
    wait_for_ip!.update!(proxy_address: '10.0.0.2', proxy_port: 6000, webshare_proxy_id: '2', previous_pool: 'datacenter')
    start = stub_request(:post, 'https://waha.example/api/sessions/5511999999999/start')

    client.start_session('5511999999999')

    expect(start).not_to have_been_requested
  end

  it 'starts once the SessionUpdater checked the proxy it wrote' do
    wait_for_ip!
    start = stub_request(:post, 'https://waha.example/api/sessions/5511999999999/start')
            .to_return(status: 201, headers: json, body: {}.to_json)

    client.start_session('5511999999999', proxy_conferido: true)

    expect(start).to have_been_requested.once
  end

  it 'starts as before once the session has its IP' do
    wait_for_ip!.update!(proxy_address: '10.0.0.2', proxy_port: 6000, webshare_proxy_id: '2')
    start = stub_request(:post, 'https://waha.example/api/sessions/5511999999999/start')
            .to_return(status: 201, headers: json, body: {}.to_json)

    client.start_session('5511999999999')

    expect(start).to have_been_requested.once
  end

  it 'starts as before with the proxy feature off' do
    wait_for_ip!
    start = stub_request(:post, 'https://waha.example/api/sessions/5511999999999/start')
            .to_return(status: 201, headers: json, body: {}.to_json)

    with_modified_env(WHATSAPP_PROXY_ENABLED: 'false') { client.start_session('5511999999999') }

    expect(start).to have_been_requested.once
  end
end
