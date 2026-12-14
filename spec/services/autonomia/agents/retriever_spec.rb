require 'rails_helper'

RSpec.describe Autonomia::Agents::Retriever do
  let(:account) { create(:account) }

  let(:agent) do
    Autonomia::Agents::Agent.create!(
      account: account, name: 'Bot', agent_type: 'custom', status: :active, enabled: true,
      instruction: 'Atenda o cliente.'
    )
  end

  describe 'query cap before embedding (C1)' do
    let(:embedding_service) { instance_double(Autonomia::Agents::EmbeddingService) }
    let(:embedded_texts) { [] }

    before do
      allow(embedding_service).to receive(:embed) do |text|
        embedded_texts << text
        [] # vetor vazio -> retrieve devolve [] sem tocar o banco
      end
      allow(Autonomia::Agents::EmbeddingService).to receive(:new).and_return(embedding_service)
    end

    it 'sends the embedding service a truncated query, never the raw oversized text' do
      # Arrange
      query = 'a' * (Autonomia::Agents::Config::MAX_QUERY_CHARS + 5_000)

      # Act
      result = described_class.new(agent: agent).retrieve(query)

      # Assert
      expect(result).to eq([])
      expect(embedded_texts.size).to eq(1)
      expect(embedded_texts.first.length).to eq(Autonomia::Agents::Config::MAX_QUERY_CHARS)
      expect(embedded_texts.first).to end_with(Autonomia::Agents::Config::TRUNCATION_SUFFIX)
      expect(embedded_texts.first).to start_with('aaa')
    end

    it 'embeds a query within the cap untouched' do
      # Arrange
      query = 'qual o horário de atendimento?'

      # Act
      described_class.new(agent: agent).retrieve(query)

      # Assert
      expect(embedded_texts).to eq([query])
    end
  end

  # #3590 — a mensagem como veio e a reescrita: cada uma faz a sua busca (a fusão: fusao_das_buscas_spec.rb).
  describe 'more than one question' do
    let(:embedded_texts) { [] }

    before do
      service = instance_double(Autonomia::Agents::EmbeddingService)
      allow(service).to receive(:embed) do |text|
        embedded_texts << text
        []
      end
      allow(Autonomia::Agents::EmbeddingService).to receive(:new).and_return(service)
    end

    it 'searches with each one, in both paths' do
      perguntas = ['e se meu remedio acabar la?', 'o seguro paga a receita nova se o remedio acabar na viagem?']

      expect(described_class.new(agent: agent).retrieve(perguntas)).to eq([])
      expect(described_class.new(agent: agent).retrieve!(perguntas)).to eq([])
      expect(embedded_texts).to eq(perguntas + perguntas)
    end

    it 'goes on with the search that worked when the other one fails, and fails only when both do', :aggregate_failures do
      falha = Autonomia::Agents::EmbeddingService::EmbeddingError.new('network_timeout')
      perguntas = %w[primeira segunda]
      service = instance_double(Autonomia::Agents::EmbeddingService)
      allow(Autonomia::Agents::EmbeddingService).to receive(:new).and_return(service)
      allow(service).to receive(:embed) { |text| text == 'segunda' ? raise(falha) : [] }
      allow(Autonomia::Agents::FusaoDasBuscas).to receive(:fundir).and_call_original

      expect(described_class.new(agent: agent).retrieve(perguntas)).to eq([])
      expect(Autonomia::Agents::FusaoDasBuscas).to have_received(:fundir).with([[]])
      expect { described_class.new(agent: agent).retrieve!(perguntas) }.to raise_error(Autonomia::Agents::EmbeddingService::EmbeddingError)

      allow(service).to receive(:embed).and_raise(falha)
      expect(described_class.new(agent: agent).retrieve(perguntas)).to eq([])
    end

    it 'searches once when the list has one question' do
      described_class.new(agent: agent).retrieve(['e se meu remedio acabar la?'])

      expect(embedded_texts).to eq(['e se meu remedio acabar la?'])
    end
  end

  describe 'embedding failure' do
    before do
      service = instance_double(Autonomia::Agents::EmbeddingService)
      allow(service).to receive(:embed).and_raise(Autonomia::Agents::EmbeddingService::EmbeddingError, 'ai_not_configured')
      allow(Autonomia::Agents::EmbeddingService).to receive(:new).and_return(service)
    end

    it 'degrades to no passages in the service path' do
      expect(described_class.new(agent: agent).retrieve('frete')).to eq([])
    end

    it 'raises in the measuring path, so a failure never reads as "found nothing"' do
      expect { described_class.new(agent: agent).retrieve!('frete') }
        .to raise_error(Autonomia::Agents::EmbeddingService::EmbeddingError, /ai_not_configured/)
    end
  end

  # B1 — modelo 3-small ATIVO (default): NN pela coluna legada `embedding` via gem neighbor. Guarda a
  # não-regressão do caminho vetorial atual com um vizinho REAL no banco (não só o short-circuit da C1).
  describe 'small embedding path (default 3-small / neighbor gem)' do
    let(:embedding_service) { instance_double(Autonomia::Agents::EmbeddingService) }
    let(:vector) { Array.new(1536) { 0.01 } }

    before do
      allow(embedding_service).to receive(:embed).and_return(vector)
      allow(Autonomia::Agents::EmbeddingService).to receive(:new).and_return(embedding_service)
    end

    it 'retrieves via the legacy embedding column and exposes neighbor_distance' do
      # Arrange — entry com embedding (vector 1536) idêntico à query (distância ~0)
      entry = agent.knowledge_entries.create!(
        account: account, content: 'frete grátis acima de R$200', status: :ready,
        chunk_index: 0, metadata: {}, embedding: vector
      )

      # Act
      result = described_class.new(agent: agent).retrieve('frete')

      # Assert
      expect(result.map(&:id)).to include(entry.id)
      expect(result.first.neighbor_distance.to_f).to be <= Autonomia::Agents::Config::RETRIEVAL_HARD_CEILING
    end
  end

  # #1431 (PR 1b) — o trecho de item só serve para achar: volta o trecho da seção que o contém, uma vez só, com a
  # distância do item; e quem lê o material inteiro não o vê.
  describe 'item pieces' do
    let(:embedding_service) { instance_double(Autonomia::Agents::EmbeddingService) }
    let(:vector) { Array.new(1536) { 0.01 } }
    let(:longe) { Array.new(1536) { |indice| indice.even? ? 0.01 : -0.01 } }
    let(:source) { agent.sources.create!(account: account, source_type: 'pdf', status: :ready, reference: 'cg.pdf') }

    before do
      allow(embedding_service).to receive(:embed).and_return(vector)
      allow(Autonomia::Agents::EmbeddingService).to receive(:new).and_return(embedding_service)
    end

    def entry(indice, content, embedding, metadata = {})
      agent.knowledge_entries.create!(account: account, source: source, content: content, status: :ready,
                                      chunk_index: indice, metadata: metadata, embedding: embedding)
    end

    it 'gives back the section piece in place of the item, once, with the distance of the item', :aggregate_failures do
      secao = entry(0, "Exclusoes\n\na) bens instalados no veiculo;\nb) blindagem;", longe, { 'material_type' => 'secao' })
      item = { 'material_type' => 'item', 'trecho_da_secao' => 0 }
      entry(1, "Exclusoes\n\na) bens instalados no veiculo;", vector, item)
      entry(2, "Exclusoes\n\nb) blindagem;", vector, item)

      result = described_class.new(agent: agent).retrieve('o som do carro tem cobertura?')

      expect(result.map(&:id)).to eq([secao.id])
      expect(result.first.neighbor_distance.to_f).to be < 0.01
    end

    it 'gives back the item itself when its section piece is not in the scope' do
      item = entry(1, "Exclusoes\n\na) bens instalados no veiculo;", vector, { 'material_type' => 'item', 'trecho_da_secao' => 7 })

      expect(described_class.new(agent: agent).retrieve('o som do carro tem cobertura?').map(&:id)).to eq([item.id])
    end

    it 'keeps the closer distance when the section piece also came on its own', :aggregate_failures do
      meio = Array.new(1536) { |indice| indice < 1100 ? 0.01 : -0.01 }
      secao = entry(0, "Exclusoes\n\na) bens instalados no veiculo;", meio, { 'material_type' => 'secao' })
      entry(1, "Exclusoes\n\na) bens instalados no veiculo;", vector, { 'material_type' => 'item', 'trecho_da_secao' => 0 })

      result = described_class.new(agent: agent).retrieve('o som do carro tem cobertura?')

      expect(result.map(&:id)).to eq([secao.id])
      expect(result.first.neighbor_distance.to_f).to be < 0.01
    end

    it 'gives back the item itself when it has no section piece to point to' do
      item = entry(0, "Perda de direitos\n\na) agravar o risco", vector, { 'material_type' => 'item' })

      expect(described_class.new(agent: agent).retrieve('agravar o risco').map(&:id)).to eq([item.id])
    end

    it 'leaves the item out of what reads the whole material' do
      secao = entry(0, 'Exclusoes', longe, { 'material_type' => 'secao' })
      entry(1, 'a) bens', vector, { 'material_type' => 'item', 'trecho_da_secao' => 0 })

      expect(source.knowledge_entries.do_material.map(&:id)).to eq([secao.id])
    end
  end

  # #1426 (decisão do Rodrigo) — material reprovado na revisão fica fora da base: o agente não o usa até a pessoa
  # resolver e segue atendendo com o resto. Vale pelo vetorial e pelo reforço lexical.
  describe 'material sent back by the review' do
    let(:embedding_service) { instance_double(Autonomia::Agents::EmbeddingService) }
    let(:vector) { Array.new(1536) { 0.01 } }

    before do
      allow(embedding_service).to receive(:embed).and_return(vector)
      allow(Autonomia::Agents::EmbeddingService).to receive(:new).and_return(embedding_service)
    end

    def entry_of(review_status, content)
      source = agent.sources.create!(account: account, source_type: 'txt', status: :ready,
                                     review_status: review_status, reference: "#{review_status}.txt")
      agent.knowledge_entries.create!(account: account, source: source, content: content, status: :ready,
                                      chunk_index: 0, metadata: {}, embedding: vector)
    end

    it 'keeps the rejected material out and answers with the rest' do
      # Arrange
      approved = entry_of('accepted', 'pastel de carne custa 8 reais')
      rejected = entry_of('needs_resend', 'pastel de carne custa 80 reais')
      reviewing = entry_of('needs_review', 'pastel de carne custa 9 reais')

      # Act
      ids = described_class.new(agent: agent).retrieve('pastel de carne').map(&:id)

      # Assert
      expect(ids).to include(approved.id)
      expect(ids).not_to include(rejected.id, reviewing.id)
    end
  end

  # B1 — modelo 3-large ativo: NN pela coluna halfvec `embedding_large` (SQL cru), não pela gem
  # neighbor sobre :embedding. Prova end-to-end do caminho grande no banco real (halfvec 3072 + hnsw).
  describe 'large embedding path (3-large / halfvec)' do
    let(:embedding_service) { instance_double(Autonomia::Agents::EmbeddingService) }
    let(:query_vector) { Array.new(3072) { 0.01 } }

    before do
      allow(Autonomia::Agents::Config).to receive(:embedding_large?).and_return(true)
      allow(embedding_service).to receive(:embed).and_return(query_vector)
      allow(Autonomia::Agents::EmbeddingService).to receive(:new).and_return(embedding_service)
    end

    def create_large_entry(content, vector)
      entry = agent.knowledge_entries.create!(
        account: account, content: content, status: :ready, chunk_index: 0, metadata: {}
      )
      # update_all: escrita direta do halfvec de teste (mesmo caminho do Ingestor).
      agent.knowledge_entries.where(id: entry.id)
           .update_all(['embedding_large = ?::halfvec', "[#{vector.join(',')}]"]) # rubocop:disable Rails/SkipsModelValidations
      entry
    end

    it 'retrieves entries via the halfvec column and exposes neighbor_distance' do
      # Arrange — chunk com embedding_large idêntico à query (distância de cosseno ~0, abaixo do teto)
      entry = create_large_entry('frete grátis acima de R$200', query_vector)

      # Act
      result = described_class.new(agent: agent).retrieve('frete')

      # Assert
      expect(result.map(&:id)).to include(entry.id)
      expect(result.first.neighbor_distance.to_f).to be <= Autonomia::Agents::Config::RETRIEVAL_HARD_CEILING
    end

    it 'ignores rows not yet backfilled (embedding_large IS NULL)' do
      # Arrange — entry só com a coluna legada, sem embedding_large
      agent.knowledge_entries.create!(
        account: account, content: 'ainda não reprocessado', status: :ready, chunk_index: 0, metadata: {}
      )

      # Act
      result = described_class.new(agent: agent).retrieve('reprocessado')

      # Assert
      expect(result).to eq([])
    end
  end

  # B3 — rerank aditivo por metadata: promove o chunk cujo metadata casa com os termos da query,
  # entre candidatos de distância parecida, SEM mutar neighbor_distance nem reabrir fora-de-escopo.
  describe '#rerank_by_metadata (B3)' do
    subject(:retriever) { described_class.new(agent: agent) }

    def entry_with(distance:, metadata:)
      entry = Autonomia::Agents::KnowledgeEntry.new(content: 'x', metadata: metadata)
      entry.define_singleton_method(:neighbor_distance) { distance }
      entry
    end

    it 'promotes a metadata-matching chunk above a slightly closer non-matching one' do
      # Arrange — e2 é vetorialmente mais perto (0.48), mas e1 casa "frete" no metadata
      match = entry_with(distance: 0.50, metadata: { 'keywords' => %w[frete entrega] })
      closer = entry_with(distance: 0.48, metadata: { 'keywords' => %w[troca devolucao] })

      # Act
      ranked = retriever.send(:rerank_by_metadata, [closer, match], 'qual o frete?')

      # Assert
      expect(ranked.first).to eq(match)
      expect(match.neighbor_distance).to eq(0.50) # inalterado (só a ordem muda)
    end

    it 'matches against the doc classification block (topics/entities)' do
      # Arrange
      match = entry_with(distance: 0.50, metadata: { 'doc' => { 'topics' => ['política de frete'] } })
      other = entry_with(distance: 0.49, metadata: { 'doc' => { 'topics' => ['garantia'] } })

      # Act
      ranked = retriever.send(:rerank_by_metadata, [other, match], 'frete')

      # Assert
      expect(ranked.first).to eq(match)
    end

    it 'is a no-op (preserves vector order) when metadata is absent' do
      # Arrange
      a = entry_with(distance: 0.30, metadata: {})
      b = entry_with(distance: 0.60, metadata: {})

      # Act
      ranked = retriever.send(:rerank_by_metadata, [a, b], 'frete')

      # Assert — ordem por distância mantida, sem bônus
      expect(ranked).to eq([a, b])
    end
  end
end
