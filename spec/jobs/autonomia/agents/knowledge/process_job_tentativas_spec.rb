require 'rails_helper'

# #3532 — o que o sistema resolve sozinho ele resolve sem pedir: falha passageira (site fora do ar, erro nosso) é lida de
# novo até 3 vezes; recusa do site, arquivo estragado e afins vão direto para a pessoa, com o motivo.
RSpec.describe Autonomia::Agents::Knowledge::ProcessJob do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:agent) { Autonomia::Agents::Agent.create!(account: account, name: 'Agente Teste', agent_type: 'support') }
  let(:source) do
    Autonomia::Agents::Source.create!(account: account, agent: agent, source_type: 'link', reference: 'https://loja.com.br',
                                      status: :pending)
  end
  let(:ingestor) { instance_double(Autonomia::Agents::Knowledge::Ingestor) }

  before { allow(Autonomia::Agents::Knowledge::Ingestor).to receive(:new).and_return(ingestor) }

  def falhar_com(erro)
    allow(ingestor).to receive(:perform)
      .and_raise(Autonomia::Agents::Knowledge::Processors::Base::ExtractionError, erro)
  end

  it 'tries a site that is down again later, and the material keeps being read' do
    falhar_com('fetch_failed: total_timeout_error')
    token = source.begin_ingestion!

    expect { described_class.perform_now(source.id, token) }
      .to have_enqueued_job(described_class).with(source.id, token, 2)

    source.reload
    expect(source).to be_processing
    expect(source.metadata[Autonomia::Agents::Source::PROGRESSO]).to eq('tentativa' => 2)
  end

  it 'gives up after the third reading and keeps the error for the reason on the screen' do
    falhar_com('http_error: 503 Service Unavailable')
    token = source.begin_ingestion!

    expect { described_class.perform_now(source.id, token, 3) }.not_to have_enqueued_job(described_class)

    source.reload
    expect(source).to be_failed
    expect(source.error).to eq('http_error: 503 Service Unavailable')
    expect(source.metadata).not_to have_key(Autonomia::Agents::Source::PROGRESSO)
  end

  it 'does not try again when the site refuses the reading' do
    falhar_com('http_error: 403 Forbidden')
    token = source.begin_ingestion!

    expect { described_class.perform_now(source.id, token) }.not_to have_enqueued_job(described_class)
    expect(source.reload).to be_failed
  end

  it 'does nothing on a scheduled try when the material was read again in the meantime' do
    falhar_com('fetch_failed: total_timeout_error')
    token = source.begin_ingestion!
    source.begin_ingestion!

    expect { described_class.perform_now(source.id, token, 2) }.not_to have_enqueued_job(described_class)
    expect(ingestor).not_to have_received(:perform)
  end
end
