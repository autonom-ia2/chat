require 'rails_helper'

# #3532 — a IA estava fora na revisão: o sistema confere de novo sozinho, uma vez, sem pedir nada à pessoa.
RSpec.describe Autonomia::Agents::Knowledge::ConferirDeNovoJob do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:agent) { Autonomia::Agents::Agent.create!(account: account, name: 'Agente Teste', agent_type: 'support') }
  let(:token) { 'tok-3532' }
  let(:source) do
    Autonomia::Agents::Source.create!(account: account, agent: agent, source_type: 'link', reference: 'https://loja.com.br',
                                      status: :ready, sync_token: token, review_status: 'needs_review',
                                      reviewed_at: Time.current, metadata: {})
  end
  let(:revisor) { instance_double(Autonomia::Agents::Knowledge::Reviewer, review_source!: true) }

  before do
    allow(Autonomia::Agents::Knowledge::Reviewer).to receive(:new).and_return(revisor)
    allow(Autonomia::Agents::Knowledge::Reviewer).to receive(:recompute_overall!)
  end

  it 'checks again a material whose review ended without an answer' do
    described_class.perform_now(source.id, token)

    expect(revisor).to have_received(:review_source!)
    expect(Autonomia::Agents::Knowledge::Reviewer).to have_received(:recompute_overall!).with(agent)
  end

  it 'does nothing when the material was read again in the meantime' do
    described_class.perform_now(source.id, 'outra-leitura')

    expect(revisor).not_to have_received(:review_source!)
  end

  it 'does nothing when the material already has a verdict' do
    source.update!(review_status: 'accepted')

    described_class.perform_now(source.id, token)

    expect(revisor).not_to have_received(:review_source!)
  end
end
