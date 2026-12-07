require 'rails_helper'

# #3451: a caixa parada esperando IP (atribuição pendente) entra na rodada como urgente; parada de propósito, não.
RSpec.describe WhatsappProxy::Triage do
  let(:account) { create(:account) }
  let(:outage) { instance_double(WhatsappProxy::Outage, general?: false, just_ended?: false, known?: true, previous_status: nil) }
  let(:triage) { described_class.new(assigner: WhatsappProxy::Assigner.new, outage: outage, sessions: sessions) }
  let(:sessions) { { '5511900000001' => { 'name' => '5511900000001', 'status' => 'STOPPED', 'config' => {} } } }

  def pending!(**attrs)
    WhatsappProxy::Assignment.create!(session_name: '5511900000001', account_id: account.id, pool: 'datacenter',
                                      assigned_at: Time.current, **attrs)
  end

  it 'gives the waiting inbox an IP, urgently' do
    expect(triage.call(pending!)).to eq([:pending, true])
  end

  it 'still treats it as waiting after the reconciliation gave the IP and before the engine got it' do
    assignment = pending!(proxy_address: '10.0.0.2', proxy_port: 6000, webshare_proxy_id: '2', previous_pool: 'datacenter',
                          previous_account_id: account.id, previous_origin: 'assigned')

    expect(triage.call(assignment)).to eq([:pending, true])
  end

  it 'waits during the backoff of a failed start' do
    expect(triage.call(pending!(apply_failures: 1, last_apply_failed_at: Time.current))).to be_nil
  end

  it 'leaves a paused hybrid connection stopped' do
    hybrid_session!('5511900000001', account).update!(paused_at: Time.current)

    expect(triage.call(pending!)).to be_nil
  end

  it 'still never touches a stopped session that has its IP' do
    assignment = pending!(proxy_address: '10.0.0.1', proxy_port: 6000, webshare_proxy_id: '1')

    expect(triage.call(assignment)).to be_nil
  end
end
