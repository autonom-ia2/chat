require 'rails_helper'

# #4278: responde, não responde ou não sei. Só o "não responde" provado mexe em alguma coisa.
RSpec.describe WhatsappProxy::Probe do
  let(:engine) { instance_double(Waha::Client) }
  let(:proxies) { (1..8).map { |i| webshare_proxy(id: i, address: "10.0.0.#{i}") } }
  let(:pool) { fake_pool('datacenter', proxies) }
  # Conectados nos IPs 6, 7 e 8; livres, de 1 a 5.
  let(:sessions) { [6, 7, 8].map { |i| session("numero-#{i}", i) } }
  let(:probe) { described_class.new(engine: engine, pool: pool, sessions: sessions, pace: described_class::JOB) }
  let(:bad) { proxies.first }

  around do |example|
    with_modified_env(WEBSHARE_DATACENTER_PROXY_ADDRESSES: (1..8).map { |i| "10.0.0.#{i}" }.join(',')) { example.run }
  end

  def session(name, last_octet, status: 'WORKING')
    { 'name' => name, 'status' => status, 'config' => { 'proxy' => { 'server' => "10.0.0.#{last_octet}:6000" } } }
  end

  def expect_nothing_known_about(proxy)
    expect([probe.dead?(proxy), probe.answers?(proxy)]).to eq([false, false])
    expect(WhatsappProxy::Quarantine.count).to eq(0)
  end

  it 'proves an IP dead with two silent attempts and witnesses that answer' do
    stub_probe(engine, dead: ['10.0.0.1'])

    2.times { probe.test!([bad, bad]) }

    expect(probe.dead?(bad)).to be(true)
    expect(engine).to have_received(:probe_proxy).with(hash_including(server: '10.0.0.1:6000'), timeout: 8).twice
    expect(WhatsappProxy::Quarantine.sole).to have_attributes(proxy_address: '10.0.0.1', reason: WhatsappProxy::Quarantine::NO_ANSWER)
    expect(pool.candidates.map(&:address)).not_to include('10.0.0.1')
  end

  it 'asks an IP that answers only once, without calling witnesses' do
    stub_probe(engine)

    2.times { probe.test!([bad]) }

    expect(probe.answers?(bad)).to be(true)
    expect(engine).to have_received(:probe_proxy).once
  end

  it 'measures the network by the witnesses, not by the numbers that are off: all of those can be dead at once' do
    stub_probe(engine, dead: (1..4).map { |i| "10.0.0.#{i}" })
    sessions.concat((1..4).map { |i| session("fora-#{i}", i, status: 'FAILED') })

    probe.test!(proxies.first(4))

    expect(proxies.first(4)).to all(satisfy { |proxy| probe.dead?(proxy) })
  end

  it 'with the witnesses silent too, condemns nobody, alerts and stops testing' do
    stub_probe(engine, dead: proxies.map(&:address))

    log = capture_log { probe.test!([bad]) }

    expect_nothing_known_about(bad)
    expect(log).to include('[alerta] ips_sem_resposta')
    expect(proxies).to all(satisfy { |proxy| probe.known?(proxy) })
  end

  # A prova da rede vale para a leva em que foi feita, e não para a rodada inteira.
  it 'stops condemning when the network falls in the middle of the round, and keeps what was already proven' do
    dead = ['10.0.0.1']
    stub_probe(engine, dead: dead)
    # Os IPs 2 e 3 são de números que caíram: não servem de testemunha na primeira leva.
    sessions.concat([2, 3].map { |i| session("fora-#{i}", i, status: 'FAILED') })
    probe.test!([bad])

    dead.replace(proxies.map(&:address))
    log = capture_log { probe.test!(proxies[1..2]) }

    expect(proxies.first(3).map { |proxy| probe.dead?(proxy) }).to eq([true, false, false])
    expect(WhatsappProxy::Quarantine.addresses).to eq(['10.0.0.1'])
    expect(log).to include('[alerta] ips_sem_resposta')
    expect(probe.known?(proxies[3])).to be(true)
  end

  it 'asks the network again for each group of the same call' do
    stub_const("#{described_class}::PARALLEL", 1)
    fallen = false
    allow(engine).to receive(:probe_proxy) do |config, **|
      fallen ||= config[:server] == '10.0.0.2:6000'
      silent = fallen || config[:server] == '10.0.0.1:6000'
      silent ? { 'ok' => false, 'error' => { 'code' => 'PROXY_TIMEOUT' } } : { 'ok' => true }
    end
    # O IP 2 é de um número que caiu: não serve de testemunha, e só é perguntado na vez dele.
    sessions << session('fora-2', 2, status: 'FAILED')

    probe.test!(proxies.first(2))

    expect(WhatsappProxy::Quarantine.addresses).to eq(['10.0.0.1'])
  end

  it 'takes the answer of a single connected number as proof of the network, even with the free IPs silent' do
    stub_probe(engine, dead: (1..7).map { |i| "10.0.0.#{i}" })

    log = capture_log { probe.test!([bad]) }

    expect(probe.dead?(bad)).to be(true)
    expect(log).not_to include('ips_sem_resposta')
  end

  context 'with no connected number on the plan' do
    let(:proxies) { (1..5).map { |i| webshare_proxy(id: i, address: "10.0.0.#{i}") } }
    let(:sessions) { [] }

    it 'measures by the free IPs: with 80% of them silent, it is the network' do
      stub_probe(engine, dead: (1..4).map { |i| "10.0.0.#{i}" })

      log = capture_log { probe.test!([bad]) }

      expect_nothing_known_about(bad)
      expect(log).to include('[alerta] ips_sem_resposta')
    end

    it 'measures by the free IPs: with fewer than that silent, it is the IP' do
      stub_probe(engine, dead: (1..3).map { |i| "10.0.0.#{i}" })

      probe.test!([bad])

      expect(probe.dead?(bad)).to be(true)
    end

    # Plano cheio, com todos fora: não há a quem perguntar. Não é prova contra o IP nem contra a rede.
    it 'does not know, and says nothing about the network, when there is no witness' do
      sessions.concat((1..5).map { |i| session("fora-#{i}", i, status: 'FAILED') })
      stub_probe(engine, dead: proxies.map(&:address))

      log = capture_log { probe.test!([bad]) }

      expect_nothing_known_about(bad)
      expect(log).not_to include('ips_sem_resposta')
      expect(probe.known?(proxies[1])).to be(false)
    end

    it 'does not take an IP as a witness of itself' do
      sessions.concat((2..5).map { |i| session("fora-#{i}", i, status: 'FAILED') })
      stub_probe(engine, dead: ['10.0.0.1'])

      log = capture_log { probe.test!([bad]) }

      expect_nothing_known_about(bad)
      expect(log).not_to include('ips_sem_resposta')
    end
  end

  it 'never condemns an IP that a connected number is using' do
    stub_probe(engine, dead: ['10.0.0.6'])

    probe.test!([proxies[5]])

    expect_nothing_known_about(proxies[5])
  end

  %w[PROXY_AUTH_FAILED PROXY_REJECTED PROXY_INVALID PROXY_FAILED].each do |code|
    it "does not read #{code} as an IP without an answer" do
      stub_probe(engine, dead: ['10.0.0.1'], code: code)

      probe.test!([bad])

      expect_nothing_known_about(bad)
    end
  end

  it 'asks once and gives up for the round when the engine does not have the test' do
    allow(engine).to receive(:probe_proxy).and_raise(Waha::Client::NotFound, '404')

    probe.test!([bad])
    probe.test!([proxies[1]])

    expect_nothing_known_about(bad)
    expect(engine).to have_received(:probe_proxy).once
  end

  it 'gives up after a few engine failures, with no alert about the IPs' do
    allow(engine).to receive(:probe_proxy).and_raise(Waha::Client::Timeout, 'x')

    log = capture_log { proxies.each { |proxy| probe.test!([proxy]) } }

    expect_nothing_known_about(bad)
    expect(engine).to have_received(:probe_proxy).exactly(described_class::MAX_ENGINE_FAILURES).times
    expect(log).not_to include('ips_sem_resposta')
  end

  it 'keeps the quarantines by test out of the daily limit, and never shortens one that already exists' do
    (1..4).each { |i| WhatsappProxy::Quarantine.no_answer!("10.0.0.#{i}", 'datacenter') }
    expect(WhatsappProxy::Quarantine.room?('datacenter')).to be(true)

    by_hand = WhatsappProxy::Quarantine.create!(proxy_address: '10.0.0.5', pool: 'datacenter', quarantined_until: 7.days.from_now, reason: 'à mão')
    WhatsappProxy::Quarantine.no_answer!('10.0.0.5', 'datacenter')

    expect(by_hand.reload).to have_attributes(reason: 'à mão', quarantined_until: be > 6.days.from_now)
  end
end
