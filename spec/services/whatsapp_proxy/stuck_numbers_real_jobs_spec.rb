require 'rails_helper'

# #4278: a rodada e os jobs de verdade, contra um motor que muda de estado a cada pedido.
RSpec.describe WhatsappProxy::StuckNumbers do
  let(:isp) { instance_double(Webshare::Client, configured?: true, proxies: [], replacements: {}) }
  let(:datacenter) { instance_double(Webshare::Client, configured?: true, replacements: {}) }
  let(:engine) { instance_double(Waha::Client, list_apps: []) }
  let(:listed) { (1..9).map { |i| webshare_proxy(id: i, address: "10.0.0.#{i}") } }
  # O que o motor sabe de cada sessão: { 'status' =>, 'config' => }.
  let(:sessions) { {} }
  let(:puts_sent) { [] }
  let(:restarts) { [] }
  let(:dead) { [] }
  let(:start) { Time.current }
  let(:stuck) { '5511900000501' }

  around do |example|
    with_modified_env(WHATSAPP_PROXY_ENABLED: 'true', WEBSHARE_ISP_PROXY_ADDRESSES: '10.5.0.1',
                      WEBSHARE_DATACENTER_PROXY_ADDRESSES: (1..9).map { |i| "10.0.0.#{i}" }.join(',')) { example.run }
  end

  before do
    Redis::Alfred.scan_each(match: 'whatsapp_proxy:*') { |key| Redis::Alfred.delete(key) }
    allow(Webshare::Client).to receive(:new).with(pool: 'isp').and_return(isp)
    allow(Webshare::Client).to receive(:new).with(pool: 'datacenter').and_return(datacenter)
    allow(datacenter).to receive(:proxies) { listed.dup }
    allow(Waha::Client).to receive(:new).and_return(engine)
    stub_engine_state
    stub_probe(engine, dead: dead)
    (1..4).each { |i| number!(i, listed[i - 1]) }
  end

  def stub_engine_state
    allow(engine).to receive(:list_sessions) { sessions.map { |name, state| state.merge('name' => name) } }
    allow(engine).to receive(:get_session) { |name, **| sessions.fetch(name).deep_dup }
    allow(engine).to receive(:update_session) { |name, config:, **| save_config(name, config) }
    allow(engine).to receive(:restart_session) { |name| restarts << name }
  end

  # O motor reinicia a sessão ao receber a configuração.
  def save_config(name, config)
    puts_sent << name
    sessions[name] = { 'status' => 'STARTING', 'config' => config.deep_dup }
  end

  def number!(index, proxy, account: create(:account))
    name = "55119000005#{index.to_s.rjust(2, '0')}"
    waha_session!(name, account)
    assign_proxy!(name, proxy, account: account, digest: proxy.credential_digest)
    sessions[name] = { 'status' => 'WORKING', 'config' => { 'proxy' => proxy.to_session_config.stringify_keys } }
    name
  end

  def sibling!(index)
    number!(index, listed.first, account: WhatsappProxy::Assignment.find_by!(session_name: stuck).account)
  end

  def set_status(status, *names)
    names.each { |name| sessions[name]['status'] = status }
  end

  def round(minute)
    travel_to(start + minute.minutes) { WhatsappProxy::ReconcileJob.perform_now }
  end

  # Roda os jobs que a rodada deixou na fila, com os argumentos que ela pôs.
  def run_queued(minute)
    queue = ActiveJob::Base.queue_adapter.enqueued_jobs
    queued = queue.select { |job| [WhatsappProxy::ApplyJob, WhatsappProxy::RestartJob].map(&:name).include?(job['job_class']) }
    queued.each { |job| queue.delete(job) }
    travel_to(start + minute.minutes) { queued.each { |job| job['job_class'].constantize.perform_now(*job['arguments']) } }
  end

  def round_and_jobs(*minutes)
    minutes.each do |minute|
      round(minute)
      run_queued(minute)
    end
  end

  def ip_of(name)
    WhatsappProxy::Assignment.find_by!(session_name: name).proxy_address
  end

  context 'with three numbers of the account on a dead IP' do
    let!(:siblings) { [stuck, sibling!(11), sibling!(12)] }

    before { dead << '10.0.0.1' }

    it 'sends no PUT when the three come back before their jobs run' do
      set_status('FAILED', *siblings)
      [0, 10, 20].each { |minute| round(minute) }
      expect(siblings.map { |name| ip_of(name) }).not_to include('10.0.0.1')

      set_status('WORKING', *siblings)
      run_queued(21)

      expect(puts_sent).to be_empty
      expect(siblings.map { |name| ip_of(name) }).to all(eq('10.0.0.1'))
      expect(WhatsappProxy::Assignment.where(session_name: siblings).pluck(:previous_pool, :apply_failures)).to all(eq([nil, 0]))
      expect(WhatsappProxy::Quarantine.addresses).to be_empty
    end

    it 'moves only the one that stayed off' do
      set_status('FAILED', *siblings)
      [0, 10, 20].each { |minute| round(minute) }

      set_status('WORKING', *siblings.first(2))
      run_queued(21)

      expect(puts_sent).to eq([siblings.last])
      expect(ip_of(siblings.last)).not_to eq('10.0.0.1')
    end

    it 'leaves alone the one that fell later and came back too, with the IP already out of quarantine' do
      set_status('FAILED', stuck)
      [0, 10].each { |minute| round(minute) }
      set_status('FAILED', *siblings)
      round(20)
      expect(siblings.map { |name| ip_of(name) }).not_to include('10.0.0.1')

      set_status('WORKING', *siblings)
      run_queued(25)

      expect(puts_sent).to be_empty
    end
  end

  it 'moves the number already proven to be on a dead IP, and nobody else, when the network falls in the middle of the round' do
    stub_const('WhatsappProxy::Probe::PARALLEL', 1)
    other = number!(5, listed[4])
    set_status('FAILED', stuck, other)
    fallen = false
    allow(engine).to receive(:probe_proxy) do |config, **|
      fallen ||= config[:server] == '10.0.0.5:6000'
      next { 'ok' => true, 'status' => 200 } unless fallen || config[:server] == '10.0.0.1:6000'

      { 'ok' => false, 'error' => { 'code' => 'PROXY_TIMEOUT' } }
    end

    log = capture_log { round_and_jobs(0, 10, 20) }

    expect(puts_sent).to eq([stuck])
    expect(ip_of(other)).to eq('10.0.0.5')
    expect(WhatsappProxy::Quarantine.addresses).to eq(['10.0.0.1'])
    expect(log).to include('[alerta] ips_sem_resposta')
  end

  context 'with the IP answering' do
    before { set_status('FAILED', stuck) }

    it 'tries the restart again in the next round when the lock was taken, and then only once' do
      [0, 10, 20].each { |minute| round(minute) }
      Redis::Alfred.set(WhatsappProxy::SessionLock.key(stuck), 'outro', nx: true, ex: 2.hours.to_i)
      run_queued(20)
      expect(restarts).to be_empty
      Redis::Alfred.delete(WhatsappProxy::SessionLock.key(stuck))

      round_and_jobs(30, 40, 50, 60)

      expect(restarts).to eq([stuck])
    end

    it 'tries again when the engine did not answer before the command, and never after it' do
      allow(engine).to receive(:get_session).and_raise(Waha::Client::Timeout, 'x')
      round_and_jobs(0, 10, 20)
      expect(restarts).to be_empty

      stub_engine_state
      allow(engine).to receive(:restart_session) do |name|
        restarts << name
        raise Waha::Client::Timeout, 'x'
      end
      round_and_jobs(30, 40, 50, 60)

      expect(restarts).to eq([stuck])
    end

    it 'restarts and alerts once in a fall that lasts for months' do
      log = capture_log { round_and_jobs(0, 10, 20, 40, *(1..12).map { |i| i * 5.days.in_minutes.to_i }) }

      expect(restarts).to eq([stuck])
      expect(log.scan('[alerta] numero_nao_voltou').size).to eq(1)
    end

    it 'restarts and alerts at most once when the mark of a number without login expires' do
      Waha::Conexoes::EstadoDaSessao.sem_login!(WhatsappProxy::SessionOwner.find(stuck).inbox_id)

      log = capture_log { round_and_jobs(0, 10, 20, 40, *(1..16).map { |i| i * 5.days.in_minutes.to_i }) }

      expect(restarts).to eq([stuck])
      expect(log.scan('[alerta] numero_nao_voltou').size).to eq(1)
    end

    it 'starts over in the next fall, on the same day' do
      log = capture_log do
        round_and_jobs(0, 10, 20, 40)
        set_status('WORKING', stuck)
        round(50)
        set_status('FAILED', stuck)
        # 40 minutos depois: o status da rodada anterior venceu, e a queda não conta como instável.
        round_and_jobs(90, 100, 110, 130)
      end

      expect(restarts).to eq([stuck, stuck])
      expect(log.scan('[alerta] numero_nao_voltou').size).to eq(2)
    end

    it 'never restarts twice with Redis failing on reads, nor at all with it failing on writes' do
      [0, 10, 20].each { |minute| round(minute) }
      allow(Redis::Alfred).to receive(:set).and_raise(Redis::CannotConnectError)
      expect { run_queued(20) }.not_to raise_error
      expect(restarts).to be_empty

      allow(Redis::Alfred).to receive(:set).and_call_original
      round_and_jobs(30)
      expect(restarts).to eq([stuck])

      allow(Redis::Alfred).to receive(:get).and_raise(Redis::CannotConnectError)
      round_and_jobs(40)
      WhatsappProxy::RestartJob.perform_now(stuck)
      expect(restarts).to eq([stuck])
    end
  end
end
