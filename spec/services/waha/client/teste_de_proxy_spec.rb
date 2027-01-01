require 'rails_helper'

# #4278: o teste de um IP a partir do motor. O pedido leva a credencial do proxy.
RSpec.describe Waha::Client::TesteDeProxy do
  let(:client) { Waha::Client.new(config: class_double(Waha::Config, api_url: 'https://waha.example', api_key: 'test-key')) }
  let(:url) { 'https://waha.example/api/proxy/probe/http' }
  let(:json) { { 'Content-Type' => 'application/json' } }
  let(:proxy) { webshare_proxy(id: 9, address: '10.0.0.9').to_session_config }

  def message_of(error_class)
    client.probe_proxy(proxy, timeout: 2)
    raise 'sem erro'
  rescue error_class => e
    e.message
  end

  it 'sends the proxy and the engine timeout in milliseconds, and waits a little longer than the engine' do
    request = stub_request(:post, url).with(body: { proxy: proxy, timeout: 2000 }.to_json)
                                      .to_return(status: 201, headers: json, body: { ok: true, status: 200 }.to_json)
    allow(HTTParty).to receive(:post).and_call_original

    expect(client.probe_proxy(proxy, timeout: 2)).to eq('ok' => true, 'status' => 200)
    expect(request).to have_been_requested.once
    expect(HTTParty).to have_received(:post).with(url, hash_including(timeout: 4, max_retries: 0))
  end

  it 'never puts the credential in the error, not even the piece left by the cut of a long answer' do
    stub_request(:post, url).to_return(status: 400, body: "bad proxy user-9:senha-9 #{'x' * 261} user-9:senha-9")

    message = message_of(Waha::Client::Error)

    expect(message).to include('[FILTERED]')
    expect(message).not_to include('senha')
    expect(message).not_to include('user-9')
  end

  it 'never puts the credential in the reason of the error either' do
    stub_request(:post, url).to_return(status: 422, headers: json, body: { error: 'bad proxy user-9:senha-9@10.0.0.9' }.to_json)

    expect { client.probe_proxy(proxy, timeout: 2) }.to raise_error(Waha::Client::Error) { |error|
      expect([error.message, error.motivo]).to all(include('[FILTERED]'))
      expect([error.message, error.motivo].join).not_to include('senha')
      expect([error.message, error.motivo].join).not_to include('user-9')
    }
  end

  it 'tells the engine without the test (404) and the engine that did not answer apart' do
    stub_request(:post, url).to_return(status: 404, body: 'Cannot POST')
    expect { client.probe_proxy(proxy, timeout: 2) }.to raise_error(Waha::Client::NotFound)

    stub_request(:post, url).to_raise(Errno::ECONNRESET)
    expect { client.probe_proxy(proxy, timeout: 2) }.to raise_error(Waha::Client::Timeout)
  end
end
