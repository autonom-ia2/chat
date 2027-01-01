require 'rails_helper'

# #3451: a caixa parada esperando IP ganha o proxy e só então liga.
RSpec.describe WhatsappProxy::ApplyJob do
  let(:webshare) { instance_double(Webshare::Client, configured?: true, replacements: {}) }
  let(:client) { instance_double(Waha::Client, update_session: {}, start_session: {}, list_sessions: [], list_apps: [], probe_proxy: {}) }
  let(:proxy) { webshare_proxy(id: 2, address: '10.0.0.2') }
  let(:account) { create(:account) }
  let(:session) { '5511900000001' }

  around do |example|
    with_modified_env(WHATSAPP_PROXY_ENABLED: 'true', WEBSHARE_DATACENTER_PROXY_ADDRESSES: '10.0.0.2',
                      WEBSHARE_ISP_PROXY_ADDRESSES: '10.5.0.1') { example.run }
  end

  before do
    allow(Webshare::Client).to receive(:new).and_return(webshare)
    allow(Waha::Client).to receive(:new).and_return(client)
    allow(webshare).to receive(:proxies).and_return([proxy])
    Redis::Alfred.delete(WhatsappProxy::SessionLock.key(session))
    waha_session!(session, account)
    WhatsappProxy::Assignment.create!(session_name: session, account_id: account.id, pool: 'datacenter', assigned_at: Time.current)
  end

  # Proxy e credencial iguais aos do IP 10.0.0.2: o atalho "já aplicado" valeria para uma sessão comum.
  def remote_with_proxy
    { 'status' => 'STOPPED', 'config' => { 'ignore' => {}, 'proxy' => proxy.to_session_config.stringify_keys } }
  end

  def stopped(server: nil)
    { 'status' => 'STOPPED', 'config' => { 'ignore' => {}, 'proxy' => ({ 'server' => server } if server) }.compact }
  end

  it 'writes the proxy first and then starts the waiting session' do
    allow(client).to receive(:get_session).and_return(stopped, stopped(server: '10.0.0.2:6000'))

    described_class.perform_now(session)

    expect(client).to have_received(:update_session)
      .with(session, config: hash_including('proxy' => hash_including('server' => '10.0.0.2:6000'))).ordered
    expect(client).to have_received(:start_session).with(session, proxy_conferido: true).ordered
    expect(WhatsappProxy::Assignment.last).to have_attributes(proxy_address: '10.0.0.2', apply_failures: 0)
    expect(WhatsappProxy::Assignment.last.credential_digest).to be_present
  end

  # O caminho real: a reconciliação (ReconcileJob#prepare) já gravou o IP na tabela antes de agendar este job.
  it 'starts the waiting session when the reconciliation already gave it the IP' do
    WhatsappProxy::Assigner.new.resolve(session, WhatsappProxy::SessionOwner.find(session), WhatsappProxy::Pool.new('datacenter'))
    expect(WhatsappProxy::Assignment.last).to have_attributes(proxy_address: '10.0.0.2', previous_pool: 'datacenter')
    allow(client).to receive(:get_session).and_return(stopped, stopped(server: '10.0.0.2:6000'))

    described_class.perform_now(session)

    expect(client).to have_received(:start_session).with(session, proxy_conferido: true)
    expect(WhatsappProxy::Assignment.last).to have_attributes(proxy_address: '10.0.0.2', previous_pool: nil)
  end

  it 'still starts when an earlier try already wrote the proxy to the engine' do
    allow(client).to receive(:get_session).and_return(remote_with_proxy, remote_with_proxy)

    described_class.perform_now(session)

    expect(client).to have_received(:start_session).with(session, proxy_conferido: true)
  end

  it 'does not start when the engine did not keep the proxy, and the inbox keeps waiting' do
    allow(client).to receive(:get_session).and_return(stopped, stopped)

    described_class.perform_now(session)

    expect(client).not_to have_received(:start_session)
    expect(WhatsappProxy::Assignment.last).to have_attributes(pending?: true, apply_failures: 1)
  end

  it 'goes back to waiting (with backoff) when the engine refuses to start' do
    allow(client).to receive(:get_session).and_return(stopped, stopped(server: '10.0.0.2:6000'))
    allow(client).to receive(:start_session).and_raise(Waha::Client::Error.new('boom', status: 500))

    described_class.perform_now(session)

    expect(WhatsappProxy::Assignment.last).to have_attributes(pending?: true, apply_failures: 1)
    expect(WhatsappProxy::Assignment.last).to be_in_backoff
  end

  it 'leaves a paused hybrid connection stopped, even with its new IP' do
    hybrid_session!('hybrid-held', account).update!(paused_at: Time.current)
    WhatsappProxy::Assignment.create!(session_name: 'hybrid-held', account_id: account.id, pool: 'isp', assigned_at: Time.current)
    Redis::Alfred.delete(WhatsappProxy::SessionLock.key('hybrid-held'))
    allow(client).to receive(:get_session).and_return(stopped)

    with_modified_env(WEBSHARE_ISP_PROXY_ADDRESSES: '10.0.0.2') { described_class.perform_now('hybrid-held') }

    expect(WhatsappProxy::Assignment.find_by!(session_name: 'hybrid-held').proxy_address).to eq('10.0.0.2')
    expect(client).not_to have_received(:update_session)
    expect(client).not_to have_received(:start_session)
  end
end
