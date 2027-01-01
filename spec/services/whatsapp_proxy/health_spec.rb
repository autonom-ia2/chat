require 'rails_helper'

RSpec.describe WhatsappProxy::Health do
  let(:session) { 'hybrid-551142155355' }

  around { |example| with_modified_env(WHATSAPP_PROXY_ENABLED: 'true') { example.run } }

  before do
    %w[unstable_rounds drops unstable_swap].each { |key| Redis::Alfred.delete("whatsapp_proxy:#{key}:#{session}") }
    %w[isp baseline].each { |scope| Redis::Alfred.delete(WhatsappProxy::Outage.episode_key(scope)) }
  end

  it 'reports unstable after UNSTABLE_ROUNDS rounds off WORKING, counting from a drop out of WORKING' do
    expect(described_class.observe!(session, 'STARTING', previous: 'WORKING')).to be_nil
    expect(described_class.observe!(session, 'FAILED', previous: 'STARTING')).to eq(:unstable)
  end

  it 'never counts a session that was not WORKING before (old FAILED)' do
    3.times { expect(described_class.observe!(session, 'FAILED', previous: 'FAILED')).to be_nil }
    expect(described_class.observe!(session, 'FAILED', previous: nil)).to be_nil
    expect(described_class.rounds(session)).to eq(0)
  end

  it 'starts over when the session is back to WORKING' do
    described_class.observe!(session, 'STARTING', previous: 'WORKING')
    described_class.observe!(session, 'WORKING', previous: 'STARTING')

    expect(described_class.observe!(session, 'STARTING', previous: 'STOPPED')).to be_nil
    expect(described_class.rounds(session)).to eq(0)
  end

  it 'knows when a session has been off for more than 24 h, and forgets it when back to WORKING' do
    Redis::Alfred.delete("whatsapp_proxy:off_since:#{session}")
    described_class.observe!(session, 'FAILED', previous: 'FAILED')

    travel_to(25.hours.from_now) { expect(described_class.off_for_long?(session)).to be(true) }
    described_class.observe!(session, 'WORKING', previous: 'FAILED')
    travel_to(25.hours.from_now) { expect(described_class.off_for_long?(session)).to be(false) }
  end

  it 'forgets how long the session was off when it goes to QR (unlinked device)' do
    Redis::Alfred.delete("whatsapp_proxy:off_since:#{session}")
    described_class.observe!(session, 'FAILED', previous: 'FAILED')
    described_class.observe!(session, 'SCAN_QR_CODE', previous: 'FAILED')

    travel_to(25.hours.from_now) { expect(described_class.off_for_long?(session)).to be(false) }
  end

  it 'counts drops seen by the Hybrid webhook (connected → connecting), not QR' do
    channel = create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    connection = WhatsappHybrid::Connection.create!(account: channel.account, inbox: channel.inbox, session_name: session,
                                                    status: 'connected', connected_phone: '1')
    manager = WhatsappHybrid::SessionManager.new(connection, client: instance_double(Waha::Client))

    manager.apply_status!('connecting')
    manager.apply_status!('connected')
    manager.apply_status!('awaiting_scan')

    expect(described_class.drops(session)).to eq(1)
  end

  # #4278: um reinício e um aviso por queda, e não por dia.
  describe 'one restart and one alert per fall' do
    before { described_class.back!(session) }

    def claims
      [described_class.confirm_restart!(session), described_class.claim_not_back_alert!(session)]
    end

    it 'gives each of them once, until the number is back to WORKING' do
      expect([claims, claims]).to eq([[true, true], [false, false]])
      expect(described_class.restarted_at(session)).to be_within(5.seconds).of(Time.current)

      %w[STOPPED SCAN_QR_CODE FAILED].each { |status| described_class.track_off!(session, status) }
      expect(claims).to eq([false, false])

      described_class.track_off!(session, 'WORKING')
      expect(claims).to eq([true, true])
    end

    it 'remembers them, and since when it is off, for as long as the fall lasts' do
      described_class.track_off!(session, 'FAILED')
      since = described_class.off_since(session)
      claims

      (1..10).each { |i| travel_to((i * 5).days.from_now) { described_class.track_off!(session, 'FAILED') } }

      travel_to(51.days.from_now) do
        expect(claims).to eq([false, false])
        expect(described_class.off_since(session)).to eq(since)
      end
    end

    it 'queues one restart at a time, and queues again when the job gives the place back or never runs' do
      expect([described_class.claim_restart!(session), described_class.claim_restart!(session)]).to eq([true, false])

      described_class.release_restart!(session)
      expect(described_class.claim_restart!(session)).to be(true)
      travel_to(31.minutes.from_now) { expect(described_class.claim_restart!(session)).to be(true) }
    end

    it 'gives nothing with Redis down' do
      allow(Redis::Alfred).to receive(:set).and_raise(Redis::CannotConnectError)

      expect([described_class.claim_restart!(session), *claims]).to eq([false, false, false])
    end
  end

  it 'never swaps when Redis is down' do
    allow(Redis::Alfred).to receive_messages(incr: nil, get: nil)
    allow(Redis::Alfred).to receive(:incr).and_raise(Redis::CannotConnectError)
    allow(Redis::Alfred).to receive(:get).and_raise(Redis::CannotConnectError)

    expect(described_class.observe!(session, 'STARTING', previous: 'WORKING')).to be_nil
    expect(described_class.observe!(session, 'STARTING', previous: 'STARTING')).to be_nil
  end
end
