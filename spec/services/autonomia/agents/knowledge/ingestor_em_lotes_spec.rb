require 'rails_helper'

# #3540 (PR 3) — a leitura grava em lotes `pending` (fora da busca) e troca a geração de uma vez no fim. A falha no meio
# deixa a geração anterior como estava.
RSpec.describe Autonomia::Agents::Knowledge::Ingestor do
  let(:account) { create(:account) }
  let(:agent) { Autonomia::Agents::Agent.create!(account: account, name: 'Agente Teste', agent_type: 'support') }
  let(:source) { Autonomia::Agents::Source.create!(account: account, agent: agent, source_type: 'pdf', status: :ready) }
  let(:processor) { instance_double(Autonomia::Agents::Knowledge::Processors::Pdf) }
  let(:embedder) { instance_double(Autonomia::Agents::EmbeddingService) }
  let(:classifier) { instance_double(Autonomia::Agents::Knowledge::DocumentClassifier, classify: {}) }
  let(:vetor) { Array.new(1536, 0.1) }
  let(:secoes) do
    [{ 'paginas' => [1, 25], 'texto' => "COBERTURAS\n\nA cobertura basica protege o veiculo contra colisao e incendio." },
     { 'paginas' => [26, 50], 'texto' => "ASSISTENCIA 24 HORAS\n\nO guincho atende ate duzentos quilometros da residencia." },
     { 'paginas' => [51, 75], 'texto' => "CARENCIA\n\nA carencia do plano e de trinta dias a partir da contratacao." }]
  end
  let!(:anterior) do
    Autonomia::Agents::KnowledgeEntry.create!(account: account, agent: agent, source: source, content: 'A geração anterior.',
                                              chunk_index: 0, status: :ready, metadata: {}, embedding: Array.new(1536, 0.2))
  end
  let(:entradas) { Autonomia::Agents::KnowledgeEntry.where(source_id: source.id) }

  def run!(token = source.begin_ingestion!)
    described_class.new(source: source, token: token).perform
  end

  before do
    stub_const("#{described_class}::LOTE", 1)
    allow(Autonomia::Agents::Knowledge::Processors::Dispatcher).to receive(:for).with(source).and_return(processor)
    allow(processor).to receive(:extract) do
      source.secoes = secoes
      secoes.pluck('texto').join("\n\n")
    end
    allow(processor).to receive(:tipo_lido).and_return('pdf')
    allow(embedder).to receive(:embed_batch) { |textos| textos.map { vetor } }
    allow(Autonomia::Agents::EmbeddingService).to receive(:new).and_return(embedder)
    allow(Autonomia::Agents::Knowledge::DocumentClassifier).to receive(:new).and_return(classifier)
  end

  it 'writes every batch as pending, out of the search, and keeps the previous generation ready until the swap', :aggregate_failures do
    visto = nil
    chamadas = 0
    allow(embedder).to receive(:embed_batch) do |textos|
      chamadas += 1
      if chamadas == 2
        # A releitura põe o material em revisão, e a busca o tira por isso; aqui conta só o filtro do status.
        retriever = Autonomia::Agents::Retriever.new(agent: agent)
        allow(retriever).to receive(:rejected_source_ids).and_return([])
        busca = retriever.send(:escopo_da_base)
        visto = { pendentes: entradas.pending.count, ready: entradas.ready.pluck(:id), na_busca: busca.where(source_id: source.id).pluck(:id) }
      end
      textos.map { vetor }
    end

    run!

    expect(visto).to eq(pendentes: 1, ready: [anterior.id], na_busca: [anterior.id])
  end

  it 'swaps the generation at once: the new pieces become ready, without the mark of the reading', :aggregate_failures do
    count = run!

    expect(count).to be >= secoes.size
    expect(entradas.pluck(:status).uniq).to eq(['ready'])
    expect(entradas.order(:chunk_index).pluck(:chunk_index)).to eq((0...count).to_a)
    expect(entradas.where(id: anterior.id)).to be_empty
    expect(entradas.pluck(:metadata).flat_map(&:keys)).not_to include(described_class::LEITURA)
  end

  it 'keeps the previous generation when the swap fails halfway', :aggregate_failures do
    ingestor = described_class.new(source: source, token: source.begin_ingestion!)
    allow(ingestor).to receive(:pendentes).and_wrap_original do |original|
      original.call.tap { |pendentes| allow(pendentes).to receive(:update_all).and_raise(ActiveRecord::StatementInvalid, 'queda') }
    end

    expect { ingestor.perform }.to raise_error(ActiveRecord::StatementInvalid)
    expect(entradas.pluck(:id)).to eq([anterior.id])
    expect(anterior.reload).to be_ready
  end

  it 'keeps the previous generation and drops its pending pieces when the embedding fails in the middle', :aggregate_failures do
    chamadas = 0
    allow(embedder).to receive(:embed_batch) do |textos|
      chamadas += 1
      raise Autonomia::Agents::EmbeddingService::EmbeddingError, 'rede' if chamadas == 2

      textos.map { vetor }
    end

    expect { run! }.to raise_error(Autonomia::Agents::EmbeddingService::EmbeddingError)
    expect(entradas.pluck(:id)).to eq([anterior.id])
    expect(anterior.reload).to be_ready
  end

  it 'stops a superseded reading before the next batch, without paying for it, and drops its pending pieces', :aggregate_failures do
    chamadas = 0
    allow(embedder).to receive(:embed_batch) do |textos|
      chamadas += 1
      source.begin_ingestion! if chamadas == 1
      textos.map { vetor }
    end

    expect { run! }.to raise_error(described_class::Superseded)
    expect(chamadas).to eq(1)
    expect(entradas.pluck(:id)).to eq([anterior.id])
  end

  it 'drops the pending pieces of a reading that stopped halfway (a deploy) when the next one finishes' do
    Autonomia::Agents::KnowledgeEntry.create!(account: account, agent: agent, source: source, content: 'Lote de uma leitura interrompida.',
                                              chunk_index: 0, status: :pending, metadata: { described_class::LEITURA => 'velha' },
                                              embedding: vetor)
    run!

    expect(entradas.pluck(:content)).not_to include(a_string_including('interrompida'))
  end

  it 'writes nothing and keeps the previous generation when every vector comes back empty', :aggregate_failures do
    allow(embedder).to receive(:embed_batch) { |textos| textos.map { [] } }

    expect { run! }.to raise_error(described_class::EmptyExtraction, 'empty_embeddings')
    expect(entradas.pluck(:id)).to eq([anterior.id])
  end
end
