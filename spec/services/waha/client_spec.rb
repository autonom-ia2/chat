require 'rails_helper'

RSpec.describe Waha::Client do
  let(:config) { class_double(Waha::Config, api_url: 'https://waha.example', api_key: 'test-key') }
  let(:client) { described_class.new(config: config) }

  describe '#check_contact_exists' do
    let(:url) { 'https://waha.example/api/contacts/check-exists?phone=5511912345678&session=vendas' }

    it 'passes the per-call timeout to HTTParty and keeps the default when none is given' do
      stub_request(:get, url).to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                                        body: { numberExists: true, chatId: '5511912345678@c.us' }.to_json)
      allow(HTTParty).to receive(:get).and_call_original

      result = client.check_contact_exists(phone: '5511912345678', session: 'vendas', timeout: 5)
      client.check_contact_exists(phone: '5511912345678', session: 'vendas')

      expect(result).to eq('numberExists' => true, 'chatId' => '5511912345678@c.us')
      expect(HTTParty).to have_received(:get).with(url, hash_including(timeout: 5)).once
      expect(HTTParty).to have_received(:get).with(url, hash_including(timeout: described_class::DEFAULT_TIMEOUT)).once
    end

    it 'fills Error#status with the HTTP code the engine answered' do
      stub_request(:get, url).to_return(status: 429, body: 'slow down')
      expect { client.check_contact_exists(phone: '5511912345678', session: 'vendas') }
        .to raise_error(described_class::Error) { |error| expect(error.status).to eq(429) }

      stub_request(:get, url).to_return(status: 404, body: 'no session')
      expect { client.check_contact_exists(phone: '5511912345678', session: 'vendas') }
        .to raise_error(described_class::NotFound) { |error| expect(error.status).to eq(404) }
    end

    it 'leaves Error#status empty when the engine did not answer' do
      stub_request(:get, url).to_raise(Net::ReadTimeout)
      expect { client.check_contact_exists(phone: '5511912345678', session: 'vendas', timeout: 5) }
        .to raise_error(described_class::Timeout) { |error| expect(error.status).to be_nil }

      stub_request(:get, url).to_raise(Errno::ECONNREFUSED)
      expect { client.check_contact_exists(phone: '5511912345678', session: 'vendas') }
        .to raise_error(described_class::Error) { |error| expect(error.status).to be_nil }
    end

    it 'dentro de um pedido de tela (max_retries: 0): sem repetição do Net::HTTP, e a conexão cortada vira Timeout (#3564)' do
      stub_request(:get, url).to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: { numberExists: false }.to_json)
      allow(HTTParty).to receive(:get).and_call_original

      client.check_contact_exists(phone: '5511912345678', session: 'vendas', timeout: 12, max_retries: 0)
      expect(HTTParty).to have_received(:get).with(url, hash_including(timeout: 12, max_retries: 0))

      stub_request(:get, url).to_raise(Errno::ECONNRESET)
      expect { client.check_contact_exists(phone: '5511912345678', session: 'vendas', max_retries: 0) }
        .to raise_error(described_class::Timeout)
    end

    # #1453: o motor respondeu 2xx (executou o pedido) mas o corpo não é JSON: não dá para confirmar o resultado.
    it 'raises InvalidResponse (still an Error) for a 2xx answer with an invalid JSON body' do
      stub_request(:get, url).to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: '{quebrado')

      expect { client.check_contact_exists(phone: '5511912345678', session: 'vendas') }
        .to raise_error(described_class::InvalidResponse, a_string_including('resposta inválida'))
    end
  end

  # O motor segura o pedido da sessão que não está esperando leitura.
  it 'waits only a few seconds for the QR code and does not repeat the request' do
    url = 'https://waha.example/api/vendas/auth/qr?format=raw'
    stub_request(:get, url).to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: { value: 'codigo' }.to_json)
    allow(HTTParty).to receive(:get).and_call_original

    expect(client.qr_value('vendas')).to eq('value' => 'codigo')
    expect(HTTParty).to have_received(:get).with(url, hash_including(timeout: 3, max_retries: 0))
  end

  describe '#list_apps' do
    let(:url) { 'https://waha.example/api/apps?session=vendas' }

    it 'uses the short limit, without repeating the request, only when the caller asks for it' do
      stub_request(:get, url).to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: [{ id: 'app_1' }].to_json)
      allow(HTTParty).to receive(:get).and_call_original

      expect(client.list_apps('vendas', **described_class::LIMITE_DA_TELA)).to eq([{ 'id' => 'app_1' }])
      expect(HTTParty).to have_received(:get).with(url, hash_including(timeout: 3, max_retries: 0)).once

      client.list_apps('vendas')
      expect(HTTParty).to have_received(:get).with(url, hash_including(timeout: 20)).once
      expect(HTTParty).to have_received(:get).with(url, hash_excluding(:max_retries)).once
    end

    [Net::ReadTimeout, Net::OpenTimeout, Errno::ECONNREFUSED, Errno::ECONNRESET, EOFError].each do |falha|
      it "tells a screen the engine did not answer on #{falha}" do
        stub_request(:get, url).to_raise(falha)

        expect { client.list_apps('vendas', **described_class::LIMITE_DA_TELA) }
          .to raise_error(described_class::Error) { |erro| expect(erro.status).to be_nil }
      end
    end
  end

  describe '#get_session' do
    let(:url) { 'https://waha.example/api/sessions/vendas' }

    it 'uses the short limit, without repeating the request, only when the caller asks for it' do
      stub_request(:get, url).to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: { status: 'WORKING' }.to_json)
      allow(HTTParty).to receive(:get).and_call_original

      expect(client.get_session('vendas', **described_class::LIMITE_DA_SESSAO)).to eq('status' => 'WORKING')
      expect(HTTParty).to have_received(:get).with(url, hash_including(timeout: 5, max_retries: 0)).once

      client.get_session('vendas')
      expect(HTTParty).to have_received(:get).with(url, hash_including(timeout: 20)).once
    end

    it 'tells a screen the engine did not answer when the connection drops' do
      stub_request(:get, url).to_raise(Errno::ECONNRESET)

      expect { client.get_session('vendas', **described_class::LIMITE_DA_SESSAO) }.to raise_error(described_class::Timeout)
    end
  end

  it 'lets a screen wait less for the session list, the quota and the time lock (#3388)' do
    %w[sessions?all=true sessions/vendas/capping sessions/vendas/timelock].each do |caminho|
      stub_request(:get, "https://waha.example/api/#{caminho}").to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: '{}')
    end
    allow(HTTParty).to receive(:get).and_call_original

    client.list_sessions(**described_class::LIMITE_DA_SESSAO)
    client.capping('vendas', **described_class::LIMITE_DA_SESSAO)
    client.timelock('vendas')

    expect(HTTParty).to have_received(:get).with(anything, hash_including(timeout: 5, max_retries: 0)).exactly(3).times
  end

  it 'creates a session with apps when provided' do
    apps = [{ id: 'br_123', session: '5511999999999', app: 'brazilian-phone-numbers', enabled: true, config: {} }]
    request = stub_request(:post, 'https://waha.example/api/sessions')
              .with do |http_request|
      body = JSON.parse(http_request.body)
      body['name'] == '5511999999999' && body['start'] == true && body['apps'] == apps.map(&:deep_stringify_keys)
    end.to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: { name: '5511999999999' }.to_json)

    client.create_session('5511999999999', start: true, config: {}, apps: apps)

    expect(request).to have_been_requested.once
  end

  it 'updates a session while preserving the supplied config and full app list' do
    config = { 'ignore' => { 'groups' => true } }
    apps = [{ 'id' => 'app_1', 'session' => '5511999999999', 'app' => 'chatwoot', 'config' => {} }]
    request = stub_request(:put, 'https://waha.example/api/sessions/5511999999999')
              .with(body: { config: config, apps: apps }.to_json)
              .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                         body: { name: '5511999999999', config: config, apps: apps }.to_json)

    result = client.update_session('5511999999999', config: config, apps: apps)

    expect(result).to include('name' => '5511999999999')
    expect(request).to have_been_requested.once
  end

  it 'omits the apps key when no apps are given, so the engine keeps the session apps (#1516)' do
    config = { 'ignore' => { 'groups' => true } }
    request = stub_request(:put, 'https://waha.example/api/sessions/5511999999999')
              .with { |http_request| JSON.parse(http_request.body) == { 'config' => config } }
              .to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: '{}')

    client.update_session('5511999999999', config: config)
    client.update_session('5511999999999', config: config, apps: nil)

    expect(request).to have_been_requested.twice
  end

  it 'never puts a proxy credential from the engine response in the error (#1516)' do
    body = { message: 'conflict', config: { proxy: { server: '10.0.0.8:6000', username: 'outro-user', password: 'outra-senha' } } }
    stub_request(:get, 'https://waha.example/api/sessions/5511999999999')
      .to_return(status: 409, headers: { 'Content-Type' => 'application/json' }, body: body.to_json)

    expect { client.get_session('5511999999999') }.to raise_error(described_class::Error) { |error|
      expect(error.message).not_to include('outra-senha')
      expect(error.message).not_to include('outro-user')
    }
  end

  it 'keeps the reason the engine gives in the body of a refusal (#3512)' do
    stub_request(:post, 'https://waha.example/api/s1/c2y/calls/C1/handover')
      .to_return(status: 409, headers: { 'Content-Type' => 'application/json' },
                 body: { error: 'no_side', message: 'Nobody joined the call on hold yet: nothing changed.' }.to_json)

    expect { client.c2y_call_handover(session: 's1', call_id: 'C1') }.to raise_error(described_class::Error) { |error|
      expect([error.status, error.motivo]).to eq([409, 'no_side'])
    }
  end

  it 'never puts a proxy credential in the reason of the error either (#4278)' do
    secret = 'outra-chave'
    body = { error: "proxy outro-user:#{secret} recusado", config: { proxy: { username: 'outro-user', password: secret } } }
    stub_request(:get, 'https://waha.example/api/sessions/5511999999999')
      .to_return(status: 409, headers: { 'Content-Type' => 'application/json' }, body: body.to_json)

    expect { client.get_session('5511999999999') }.to raise_error(described_class::Error) { |error|
      expect([error.message, error.motivo]).to all(include('[FILTERED]'))
      expect([error.message, error.motivo].join).not_to include(secret)
      expect([error.message, error.motivo].join).not_to include('outro-user')
    }
  end

  describe 'espera da ligação dentro do pedido da tela (#3599)' do
    let(:url) { 'https://waha.example/api/s1/c2y/calls/C1/hold' }

    it 'o hold espera só o limite da tela; sem limite, fica o padrão' do
      stub_request(:post, url).to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: '{}')
      stub_request(:post, 'https://waha.example/api/s1/c2y/calls/C1/resume')
        .to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: '{}')
      allow(HTTParty).to receive(:post).and_call_original

      client.c2y_call_hold(session: 's1', call_id: 'C1', **described_class::LIMITE_DA_TELA)
      client.c2y_call_resume(session: 's1', call_id: 'C1')

      expect(HTTParty).to have_received(:post).with(url, hash_including(timeout: 3, max_retries: 0)).once
      expect(HTTParty).to have_received(:post)
        .with('https://waha.example/api/s1/c2y/calls/C1/resume', hash_including(timeout: described_class::DEFAULT_TIMEOUT))
    end

    [Net::ReadTimeout, Errno::ECONNRESET, EOFError].each do |falha|
      it "#{falha}: chega como Timeout (o cartão diz que não deu), não como erro de servidor" do
        stub_request(:post, url).to_raise(falha)

        expect { client.c2y_call_hold(session: 's1', call_id: 'C1', **described_class::LIMITE_DA_TELA) }
          .to raise_error(described_class::Timeout)
      end
    end
  end

  it 'never puts the proxy credential in the error when the engine echoes it (#1516)' do
    config = { ignore: {}, proxy: { server: '10.0.0.9:6000', username: 'user-9', password: 'senha-9' } }
    stub_request(:post, 'https://waha.example/api/sessions')
      .to_return(status: 400, body: '{"message":"bad proxy user-9:senha-9@10.0.0.9:6000"}')

    expect { client.create_session('5511999999999', config: config) }.to raise_error(described_class::Error) { |error|
      expect(error.message).not_to include('senha-9')
      expect(error.message).not_to include('user-9')
      expect(error.message).to include('[FILTERED]')
    }
  end

  it 'detects the Brazilian resolver module when the route exists but the session app is not configured' do
    request = stub_request(:get, 'https://waha.example/api/apps/brazilian-phone-numbers/5511999999999/cache/stats')
              .to_return(
                status: 404,
                headers: { 'Content-Type' => 'application/json' },
                body: {
                  message: "App 'brazilian-phone-numbers' is not enabled for session '5511999999999'",
                  error: 'Not Found',
                  statusCode: 404
                }.to_json
              )

    expect(client.brazilian_phone_numbers_available?('5511999999999')).to be(true)
    expect(request).to have_been_requested.once
  end

  it 'reports the Brazilian resolver module unavailable when its route is not registered' do
    request = stub_request(:get, 'https://waha.example/api/apps/brazilian-phone-numbers/5511999999999/cache/stats')
              .to_return(
                status: 404,
                headers: { 'Content-Type' => 'application/json' },
                body: {
                  message: 'Cannot GET /api/apps/brazilian-phone-numbers/5511999999999/cache/stats',
                  error: 'Not Found',
                  statusCode: 404
                }.to_json
              )

    expect(client.brazilian_phone_numbers_available?('5511999999999')).to be(false)
    expect(request).to have_been_requested.once
  end

  it 'raises on an unexpected resolver capability response' do
    stub_request(:get, 'https://waha.example/api/apps/brazilian-phone-numbers/5511999999999/cache/stats')
      .to_return(status: 500, body: '{}')

    expect { client.brazilian_phone_numbers_available?('5511999999999') }
      .to raise_error(Waha::Client::Error, /WAHA GET/)
  end

  it 'reads an existing app by id' do
    request = stub_request(:get, 'https://waha.example/api/apps/app_123')
              .with(headers: { 'X-Api-Key' => 'test-key' })
              .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                         body: { id: 'app_123', app: 'chatwoot' }.to_json)

    expect(client.get_app('app_123')).to include('id' => 'app_123', 'app' => 'chatwoot')
    expect(request).to have_been_requested.once
  end

  it 'updates an existing app with the complete payload' do
    payload = {
      'id' => 'app_123',
      'session' => '5511999999999',
      'app' => 'chatwoot',
      'enabled' => true,
      'config' => { 'conversations' => { 'outgoing' => 'message' } }
    }
    request = stub_request(:put, 'https://waha.example/api/apps/app_123')
              .with(headers: { 'X-Api-Key' => 'test-key' }, body: payload.to_json)
              .to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: payload.to_json)

    expect(client.update_app('app_123', payload)).to eq(payload)
    expect(request).to have_been_requested.once
  end
end
