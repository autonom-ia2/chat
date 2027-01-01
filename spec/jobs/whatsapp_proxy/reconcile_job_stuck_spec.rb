require 'rails_helper'

# #4278: número preso fora do ar. Com o IP sem resposta ao motor, troca de IP; com o IP respondendo, reinicia uma vez e avisa.
RSpec.describe WhatsappProxy::ReconcileJob do
  let(:isp) { instance_double(Webshare::Client, configured?: true, proxies: [], replacements: {}) }
  let(:datacenter) { instance_double(Webshare::Client, configured?: true, replacements: {}) }
  let(:engine) { instance_double(Waha::Client) }
  let(:statuses) { {} }
  let(:engine_state) { {} }
  let(:listed) { (1..9).map { |i| webshare_proxy(id: i, address: "10.0.0.#{i}") } }
  let(:dead) { [] }
  let(:start) { Time.current }
  let(:stuck) { '5511900000301' }

  around do |example|
    with_modified_env(WHATSAPP_PROXY_ENABLED: 'true', WEBSHARE_ISP_PROXY_ADDRESSES: '10.5.0.1',
                      WEBSHARE_DATACENTER_PROXY_ADDRESSES: (1..40).map { |i| "10.0.0.#{i}" }.join(',')) { example.run }
  end

  before do
    Redis::Alfred.delete(WhatsappProxy::Outage::PREVIOUS_KEY)
    %w[isp datacenter baseline].each { |scope| Redis::Alfred.delete(WhatsappProxy::Outage.episode_key(scope)) }
    allow(Webshare::Client).to receive(:new).with(pool: 'isp').and_return(isp)
    allow(Webshare::Client).to receive(:new).with(pool: 'datacenter').and_return(datacenter)
    allow(datacenter).to receive(:proxies) { listed.dup }
    allow(Waha::Client).to receive(:new).and_return(engine)
    allow(engine).to receive(:list_sessions) { engine_view(statuses, engine: engine_state) }
    stub_probe(engine, dead: dead)
    (1..4).each { |i| number!(i, listed[i - 1]) }
  end

  # Cada número numa conta, com o IP de mesmo número.
  def number!(index, proxy, account: create(:account))
    name = "55119000003#{index.to_s.rjust(2, '0')}"
    waha_session!(name, account)
    assign_proxy!(name, proxy, account: account, digest: proxy.credential_digest)
    %w[unstable_rounds drops unstable_swap gone_seen].each { |key| Redis::Alfred.delete("whatsapp_proxy:#{key}:#{name}") }
    WhatsappProxy::Health.back!(name)
    name
  end

  def round(minute, changes = {})
    statuses.merge!(changes)
    travel_to(start + minute.minutes) { described_class.perform_now }
  end

  # Visto fora desde a primeira rodada (nunca WORKING): não vira "instável", o caminho antigo.
  def rounds(*minutes)
    minutes.each { |minute| round(minute) }
  end

  def jobs(job_class)
    ActiveJob::Base.queue_adapter.enqueued_jobs.select { |job| job['job_class'] == job_class.name }.map { |job| job['arguments'].first }
  end

  def changed
    jobs(WhatsappProxy::ApplyJob)
  end

  def restarted
    jobs(WhatsappProxy::RestartJob)
  end

  def ip_of(name)
    WhatsappProxy::Assignment.find_by!(session_name: name).proxy_address
  end

  def inbox_of(name)
    Inbox.find(WhatsappProxy::SessionOwner.find(name).inbox_id)
  end

  context 'when the IP of the number does not answer' do
    before do
      dead << '10.0.0.1'
      statuses[stuck] = 'FAILED'
    end

    it 'moves it to an IP that answers, in the third round, and touches nobody else' do
      rounds(0, 10)
      expect(changed).to be_empty

      round(20)

      expect(changed).to eq([stuck])
      expect(ip_of(stuck)).to be_in((5..9).map { |i| "10.0.0.#{i}" })
      expect(WhatsappProxy::Quarantine.sole).to have_attributes(proxy_address: '10.0.0.1', reason: WhatsappProxy::Quarantine::NO_ANSWER)
      expect(restarted).to be_empty
    end

    it 'never gives it another dead IP' do
      dead.push('10.0.0.5', '10.0.0.6')

      rounds(0, 10, 20)

      expect(ip_of(stuck)).to be_in(%w[10.0.0.7 10.0.0.8 10.0.0.9])
    end

    it 'moves it even when it already changed IP today and the daily limit of quarantines is spent' do
      WhatsappProxy::Health.claim_swap!(stuck)
      3.times { |i| WhatsappProxy::Quarantine.put!("10.9.0.#{i}", 'datacenter', 'instável') }

      rounds(0, 10, 20)

      expect(changed).to eq([stuck])
    end

    it 'moves it after a general outage that ended without it' do
      round(0, stuck => 'WORKING')
      round(10, stuck => 'FAILED', '5511900000302' => 'FAILED', '5511900000303' => 'FAILED')
      expect(WhatsappProxy::Outage.active?('datacenter')).to be(true)
      round(20, '5511900000302' => 'WORKING', '5511900000303' => 'WORKING')
      expect(WhatsappProxy::Outage.active?('datacenter')).to be(false)

      round(30)

      expect(changed).to eq([stuck])
    end

    it 'tests an IP shared by several numbers once per round, and moves all of them' do
      account = WhatsappProxy::Assignment.find_by!(session_name: stuck).account
      siblings = [11, 12].map { |index| number!(index, listed.first, account: account) }
      siblings.each { |name| statuses[name] = 'STARTING' }

      rounds(0, 10, 20)

      expect(changed).to contain_exactly(stuck, *siblings)
      expect(engine).to have_received(:probe_proxy).with(hash_including(server: '10.0.0.1:6000'), timeout: 8).twice
    end

    it 'does not believe the test when a connected number uses the same IP' do
      number!(11, listed.first, account: WhatsappProxy::Assignment.find_by!(session_name: stuck).account)

      rounds(0, 10, 20)

      expect(changed).to be_empty
      expect(WhatsappProxy::Quarantine.count).to eq(0)
    end

    it 'waits with an alert while no free IP answers, and moves as soon as one does' do
      listed.replace(listed.first(5))
      dead << '10.0.0.5'

      log = capture_log { rounds(0, 10, 20) }
      expect(changed).to be_empty
      expect(log).to include('[alerta] sem_ip_para_trocar', '1 fora do ar')
      expect(WhatsappProxy::Assignment.find_by!(session_name: stuck)).to have_attributes(proxy_address: '10.0.0.1', apply_failures: 0)

      listed << webshare_proxy(id: 6, address: '10.0.0.6')
      round(30)

      expect(changed).to eq([stuck])
      expect(ip_of(stuck)).to eq('10.0.0.6')
    end

    it 'changes nothing and quarantines nothing when almost every IP is silent, and alerts' do
      dead.replace(listed.map(&:address))

      log = capture_log { rounds(0, 10, 20) }

      expect(changed + restarted).to be_empty
      expect(WhatsappProxy::Quarantine.count).to eq(0)
      expect(log).to include('[alerta] ips_sem_resposta')
    end

    it 'changes nothing when the engine cannot tell' do
      [Waha::Client::Timeout, Waha::Client::NotFound].each_with_index do |error, index|
        allow(engine).to receive(:probe_proxy).and_raise(error, 'x')
        rounds(0, 10, 20 + index)
      end

      expect(changed + restarted).to be_empty
      expect(WhatsappProxy::Quarantine.count).to eq(0)
    end

    it 'changes nothing with Redis down' do
      rounds(0, 10)
      allow(Redis::Alfred).to receive(:get).and_raise(Redis::CannotConnectError)

      round(20)

      expect(changed + restarted).to be_empty
      expect(WhatsappProxy::Quarantine.count).to eq(0)
    end

    %w[STOPPED SCAN_QR_CODE].each do |status|
      it "never touches nor tests a number in #{status}" do
        statuses[stuck] = status

        rounds(0, 10, 20, 30)

        expect(changed + restarted).to be_empty
        expect(engine).not_to have_received(:probe_proxy)
      end
    end

    it 'never touches a number without login' do
      Waha::Conexoes::EstadoDaSessao.sem_login!(inbox_of(stuck).id)

      rounds(0, 10, 20, 30)

      expect(changed + restarted).to be_empty
    end

    it 'never touches a paused Hybrid' do
      name = '5511900000399'
      account = create(:account)
      proxy = webshare_proxy(id: 50, address: '10.5.0.1')
      hybrid_session!(name, account).update!(paused_at: start)
      assign_proxy!(name, proxy, account: account, pool: 'isp')
      allow(isp).to receive(:proxies).and_return([proxy])
      WhatsappProxy::Health.back!(name)
      statuses.merge!(stuck => 'WORKING', name => 'FAILED')

      rounds(0, 10, 20, 40)

      expect(changed + restarted).to be_empty
      expect(engine).not_to have_received(:probe_proxy)
    end

    it 'never touches a number blocked by WhatsApp, until the block ends' do
      Waha::Conexao.aberta_da(inbox_of(stuck)).update!(motivo: Waha::Conexoes::MotivoDaQueda::BLOQUEADO, motivo_ate: start + 35.minutes)

      rounds(0, 10, 20, 30)
      expect(changed + restarted).to be_empty

      round(40)
      expect(changed).to eq([stuck])
    end

    it 'leaves a number that came back alone, even with its IP still in quarantine' do
      WhatsappProxy::Quarantine.no_answer!('10.0.0.1', 'datacenter')
      statuses[stuck] = 'WORKING'

      rounds(0, 10, 20)

      expect(changed).to be_empty
    end
  end

  context 'when the IP answers and the number stays off' do
    before { statuses[stuck] = 'FAILED' }

    it 'restarts it once, keeps the IP, and alerts once when it does not come back' do
      rounds(0, 10, 20)
      expect(restarted).to eq([stuck])
      travel_to(start + 20.minutes) { WhatsappProxy::Health.confirm_restart!(stuck) } # o RestartJob rodou

      early = capture_log { round(30) }
      late = capture_log { rounds(40, 50) }

      expect(early).not_to include('numero_nao_voltou')
      expect(late).to include('[alerta] numero_nao_voltou', 'fora há 40 min')
      expect(restarted).to eq([stuck])
      expect(changed).to be_empty
      expect(ip_of(stuck)).to eq('10.0.0.1')
      expect(WhatsappProxy::Quarantine.count).to eq(0)
    end

    it 'says nothing when it comes back after the restart' do
      rounds(0, 10, 20)
      travel_to(start + 20.minutes) { WhatsappProxy::Health.confirm_restart!(stuck) }

      log = capture_log do
        round(30, stuck => 'WORKING')
        round(40)
      end

      expect(log).not_to include('numero_nao_voltou')
    end

    it 'does not restart anyone during a general outage' do
      round(0, stuck => 'WORKING')
      down = (1..3).to_h { |i| ["551190000030#{i}", 'FAILED'] }
      round(10, down)
      rounds(20, 30, 40)

      expect(WhatsappProxy::Outage.active?('datacenter')).to be(true)
      expect(changed + restarted).to be_empty
    end
  end

  it 'moves dozens of numbers on dead IPs in one round, with the connected ones untouched' do
    listed.replace((1..40).map { |i| webshare_proxy(id: i, address: "10.0.0.#{i}") })
    names = (5..16).map { |i| number!(i, listed[i - 1]) }
    names.each { |name| statuses[name] = 'FAILED' }
    dead.concat((5..16).map { |i| "10.0.0.#{i}" })

    rounds(0, 10, 20)

    expect(changed).to match_array(names)
    expect(WhatsappProxy::Assignment.where(session_name: names).pluck(:proxy_address) & dead).to be_empty
  end
end
