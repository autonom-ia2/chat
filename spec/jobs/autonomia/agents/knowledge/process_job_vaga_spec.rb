require 'rails_helper'

# #3540 — com as leituras de arquivo todas ocupadas (Knowledge::LeituraPesada), o material espera a vez na fila, sem
# gastar tentativa e sem parecer parado na tela.
RSpec.describe Autonomia::Agents::Knowledge::ProcessJob do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:agent) { Autonomia::Agents::Agent.create!(account: account, name: 'Agente Teste', agent_type: 'support') }
  let(:source) do
    Autonomia::Agents::Source.create!(account: account, agent: agent, source_type: 'pdf', reference: 'manual.pdf', status: :pending).tap do |fonte|
      fonte.file.attach(io: StringIO.new('%PDF-1.4'), filename: 'manual.pdf')
    end
  end

  before do
    stub_const('Autonomia::Agents::Knowledge::LeituraPesada::LEVE', 0)
    allow(Autonomia::Agents::Knowledge::LeituraPesada).to receive(:entrar).and_return(false)
  end

  it 'goes back to the queue without reading, keeping the attempt' do
    token = source.begin_ingestion!
    allow(Autonomia::Agents::Knowledge::Ingestor).to receive(:new)

    expect { described_class.perform_now(source.id, token, 2, 1) }
      .to have_enqueued_job(described_class).with(source.id, token, 2, 1)
    expect(Autonomia::Agents::Knowledge::Ingestor).not_to have_received(:new)
  end

  it 'keeps the material being read on the screen' do
    token = source.begin_ingestion!
    travel_to(Autonomia::Agents::Source::TETO_DA_RELEITURA.from_now - 1.minute) { described_class.perform_now(source.id, token) }

    travel_to(Autonomia::Agents::Source::TETO_DA_RELEITURA.from_now + 1.minute) do
      source.reload
      expect(source).to be_lendo_agora
      expect(source.metadata[Autonomia::Agents::Source::PROGRESSO]).to eq('na_fila' => true)
    end
  end
end
