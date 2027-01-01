require 'rails_helper'

# #4278: o reinício da sessão presa com o IP respondendo relê tudo antes de agir.
RSpec.describe WhatsappProxy::RestartJob do
  let(:account) { create(:account) }
  let(:session) { '5511900000401' }
  let(:client) { instance_double(Waha::Client, restart_session: {}) }

  before do
    allow(Waha::Client).to receive(:new).and_return(client)
    allow(client).to receive(:get_session).and_return({ 'status' => 'FAILED' })
    Redis::Alfred.delete(WhatsappProxy::SessionLock.key(session))
    WhatsappProxy::Health.back!(session)
  end

  # Nem reinicia nem gasta o reinício desta queda: a rodada seguinte pode agendar outro.
  def expect_untouched
    WhatsappProxy::Health.claim_restart!(session)
    described_class.perform_now(session)
    expect(client).not_to have_received(:restart_session)
    expect(WhatsappProxy::Health.restarted_at(session)).to be_nil
    expect(WhatsappProxy::Health.claim_restart!(session)).to be(true)
    WhatsappProxy::Health.release_restart!(session)
  end

  it 'restarts a session that is still off' do
    waha_session!(session, account)

    described_class.perform_now(session)

    expect(client).to have_received(:restart_session).with(session).once
    expect(WhatsappProxy::Health.restarted_at(session)).to be_present
  end

  it 'does not repeat the command in the same fall, not even when its answer was lost' do
    waha_session!(session, account)
    allow(client).to receive(:restart_session).and_raise(Waha::Client::Timeout, 'x')

    2.times { described_class.perform_now(session) }

    expect(client).to have_received(:restart_session).once
  end

  %w[WORKING STOPPED SCAN_QR_CODE].each do |status|
    it "leaves a session in #{status} alone" do
      waha_session!(session, account)
      allow(client).to receive(:get_session).and_return({ 'status' => status })

      expect_untouched
    end
  end

  it 'leaves a blocked number, a paused Hybrid and a session without an inbox alone' do
    expect_untouched

    hybrid_session!(session, account).update!(paused_at: Time.current)
    expect_untouched

    WhatsappHybrid::Connection.delete_all
    inbox = waha_session!(session, account).inbox
    Waha::Conexao.aberta_da(inbox).update!(motivo: Waha::Conexoes::MotivoDaQueda::BLOQUEADO)
    expect_untouched
  end

  it 'waits for nobody: with the session lock taken, does nothing' do
    waha_session!(session, account)
    Redis::Alfred.set(WhatsappProxy::SessionLock.key(session), 'outro', nx: true, ex: 60)

    expect_untouched
  ensure
    Redis::Alfred.delete(WhatsappProxy::SessionLock.key(session))
  end

  it 'only logs when the engine does not answer' do
    waha_session!(session, account)
    allow(client).to receive(:get_session).and_raise(Waha::Client::Timeout, 'x')

    log = capture_log { expect_untouched }

    expect(log).to include('não reiniciou')
  end

  it 'does nothing with Redis down' do
    waha_session!(session, account)
    allow(Redis::Alfred).to receive(:set).and_raise(Redis::CannotConnectError)

    expect { described_class.perform_now(session) }.not_to raise_error
    expect(client).not_to have_received(:restart_session)
  end
end
