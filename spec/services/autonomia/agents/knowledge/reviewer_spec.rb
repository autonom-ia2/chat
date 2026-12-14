require 'rails_helper'

RSpec.describe Autonomia::Agents::Knowledge::Reviewer do
  describe '.recompute_overall!' do
    let(:account) { create(:account) }
    let(:agent) do
      Autonomia::Agents::Agent.create!(account: account, name: 'Agente Teste', agent_type: 'support')
    end
    # Sem credencial de IA o topic_map degrada para a derivação determinística (resumos), o que
    # torna o teste estável e sem chamadas externas.
    let(:resolver) { instance_double(Crm::Ai::CredentialResolver, resolve: nil) }

    before do
      allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(resolver)
    end

    def create_source(status:, review_status:, summary: nil, score: nil)
      Autonomia::Agents::Source.create!(
        account: account, agent: agent, source_type: 'txt', status: status,
        review_status: review_status, review_summary: summary,
        quality_score: score, metadata: { 'chunk_count' => 1 }
      )
    end

    it 'keeps an accepted source that failed transiently in the topic_map and knowledge_summary (G6)' do
      # Arrange — fonte boa que falhou num re-sync transitório: mark_failed! restaurou o parecer
      # 'accepted' (entries antigos seguem servíveis via Retriever), mas o status ficou 'failed'.
      create_source(status: :ready, review_status: 'accepted',
                    summary: 'Horários e políticas de atendimento.', score: 90)
      create_source(status: :failed, review_status: 'accepted',
                    summary: 'Tabela de preços dos planos.', score: 90)

      # Act
      described_class.recompute_overall!(agent)

      # Assert — os temas da fonte failed+accepted NÃO somem do agregado.
      agent.reload
      expect(agent.topic_map).to contain_exactly(
        'Horários e políticas de atendimento.', 'Tabela de preços dos planos.'
      )
      expect(agent.knowledge_summary).to be_present
      expect(agent.knowledge_confidence.to_f).to eq(0.9)
    end

    # #3536 — a base semeada do contratado nasce aceita, sem nota, com 480 trechos (Universal): na média, a confiança do
    # material de 88 com 60 trechos caía de 0,88 para 0,10.
    it 'leaves the base the system seeds out of the confidence' do
      Autonomia::Agents::Source.create!(account: account, agent: agent, source_type: 'txt', status: :ready,
                                        review_status: 'accepted', quality_score: 88, metadata: { 'chunk_count' => 60 })
      Autonomia::Agents::Source.create!(account: account, agent: agent, source_type: 'md', status: :ready, review_status: 'accepted',
                                        metadata: { Autonomia::Agents::Contratados::Base::MARCA_DA_FONTE => true,
                                                    'chunk_count' => 480 })
      Autonomia::Agents::Source.create!(account: account, agent: agent, source_type: 'md', status: :ready, review_status: 'accepted',
                                        metadata: { 'guide_scope' => 'product', 'chunk_count' => 315 })

      described_class.recompute_overall!(agent)

      expect(agent.reload.knowledge_confidence.to_f).to eq(0.88)
    end

    it 'gives no confidence to an agent that has only the seeded base' do
      seeded = Autonomia::Agents::Source.new(review_status: 'accepted',
                                             metadata: { Autonomia::Agents::Contratados::Base::MARCA_DA_FONTE => true,
                                                         'chunk_count' => 480 })

      expect(described_class.overall_confidence([seeded])).to eq(0)
    end

    it 'excludes failed sources that were never accepted' do
      # Arrange — primeira ingestão falhou: previous_review_attributes restaura como needs_review
      # (nunca-revisada não é promovida) e a fonte não pode alimentar o agregado.
      create_source(status: :ready, review_status: 'accepted',
                    summary: 'Horários e políticas de atendimento.', score: 90)
      create_source(status: :failed, review_status: 'needs_review',
                    summary: 'Resumo órfão que não deve entrar.')

      # Act
      described_class.recompute_overall!(agent)

      # Assert
      agent.reload
      expect(agent.topic_map).to contain_exactly('Horários e políticas de atendimento.')
    end
  end

  describe '#sample_chunks_text (G5 — amostra estratificada)' do
    let(:account) { create(:account) }
    let(:agent) do
      Autonomia::Agents::Agent.create!(account: account, name: 'Agente Teste', agent_type: 'support')
    end
    let(:source) do
      Autonomia::Agents::Source.create!(account: account, agent: agent, source_type: 'txt', status: :ready)
    end

    def add_chunks(count, chars: 20)
      count.times do |i|
        Autonomia::Agents::KnowledgeEntry.create!(
          account: account, agent: agent, source: source, status: :ready,
          chunk_index: i, content: "CHUNK-#{i} #{'x' * chars}"
        )
      end
    end

    def sample_for(src)
      described_class.new(source: src, token: 'tok').send(:sample_chunks_text)
    end

    it 'includes every chunk when the source has at most MAX chunks' do
      # Arrange
      add_chunks(10)

      # Act
      text = sample_for(source)

      # Assert
      (0..9).each { |i| expect(text).to include("CHUNK-#{i} ") }
    end

    it 'spans first, middle and last chunk and caps the count at MAX for a large source' do
      # Arrange
      add_chunks(100)

      # Act
      text = sample_for(source)

      # Assert
      expect(text).to include('CHUNK-0 ')
      expect(text).to include('CHUNK-99 ')
      middle = (30..70).any? { |i| text.include?("CHUNK-#{i} ") }
      expect(middle).to be(true)
      expect(text.split("\n---\n").size).to be <= described_class::SAMPLE_MAX_CHUNKS
    end

    it 'keeps first AND last chunk under budget for a pathological large document' do
      # Arrange — cada chunk maior que o truncamento por chunk: se o teto agregado fosse menor que
      # a amostra máxima, o corte final descartaria o ÚLTIMO chunk (regressão pega pelo Codex).
      add_chunks(400, chars: 4000)

      # Act
      text = sample_for(source)

      # Assert — teto respeitado E o fim do documento continua representado.
      expect(text.length).to be <= described_class::SAMPLE_TOTAL_CHARS
      expect(text).to include('CHUNK-0 ')
      expect(text).to include('CHUNK-399 ')
    end
  end

  # #1426 (t4e) — PDF grande: o Revisor lê também o índice por seção do material inteiro, não só a amostra.
  describe '#review_input_text with the summary by section' do
    let(:account) { conta_da_fase2 }
    let(:agent) { Autonomia::Agents::Agent.create!(account: account, name: 'Agente Teste', agent_type: 'support') }

    it 'lists the pages and the summary of every section' do
      source = Autonomia::Agents::Source.create!(
        account: account, agent: agent, source_type: 'pdf', status: :ready,
        metadata: { Autonomia::Agents::Source::RESUMO_POR_SECAO => [
          { 'paginas' => [1, 25], 'resumo' => 'Coberturas basicas.', 'temas' => ['Coberturas'] },
          { 'paginas' => [201, 225], 'resumo' => 'Assistencia 24 horas.', 'temas' => ['Guincho'] }
        ] }
      )

      text = described_class.new(source: source, token: 'tok').send(:review_input_text)

      expect(text).to include('Páginas 1–25: Coberturas basicas. (temas: Coberturas)')
      expect(text).to include('Páginas 201–225: Assistencia 24 horas. (temas: Guincho)')
    end

    it 'leaves the index out when the material has no sections' do
      source = Autonomia::Agents::Source.create!(account: account, agent: agent, source_type: 'pdf', status: :ready)

      expect(described_class.new(source: source, token: 'tok').send(:review_input_text)).not_to include('Páginas')
    end
  end

  # #3532 — decisão do Rodrigo (09/12/2026): "fraca legível passa com aviso". Reprova só defeito técnico.
  describe '#review_source! (regra do §5)' do
    let(:account) { create(:account) }
    let(:agent) { Autonomia::Agents::Agent.create!(account: account, name: 'Agente Teste', agent_type: 'support') }
    let(:token) { 'tok-3532' }
    let(:source) do
      Autonomia::Agents::Source.create!(account: account, agent: agent, source_type: 'link', status: :ready,
                                        reference: 'https://www.loja.com.br', sync_token: token,
                                        metadata: { 'chunk_count' => 3 })
    end

    def parecer(**campos)
      { 'quality_score' => 48, 'confidence' => 'media', 'label' => 'fraca', 'reason' => 'Fala pouco de preços.',
        'recommendation' => 'aceitar', 'summary' => 'História da loja.', 'faltou' => %w[precos prazos] }.merge(campos.stringify_keys)
    end

    def revisar(resposta, fonte: source)
      revisor = described_class.new(source: fonte, token: token)
      allow(revisor).to receive(:request_review).and_return(resposta)
      revisor.review_source!
      fonte.reload
    end

    it 'accepts a weak but readable material and keeps what is missing' do
      revisado = revisar(parecer)

      expect(revisado.review_status).to eq('accepted')
      expect(revisado.review_label).to eq('fraca')
      expect(revisado.review_summary).to eq('História da loja.')
      expect(revisado.metadata[Autonomia::Agents::Source::FALTOU]).to eq(%w[precos prazos])
      expect(revisado.metadata['chunk_count']).to eq(3)
      expect(revisado.metadata[Autonomia::Agents::Source::RECOMENDACAO]).to eq('aceitar')
    end

    it 'still asks for another material when the confidence is low, even if the model said accept' do
      revisado = revisar(parecer('confidence' => 'baixa'))

      expect(revisado.review_status).to eq('needs_resend')
      expect(revisado.review_summary).to be_nil
      expect(revisado.metadata).not_to have_key(Autonomia::Agents::Source::FALTOU)
    end

    it 'asks for another material when the model asks for it, and keeps what the model recommended' do
      revisado = revisar(parecer('recommendation' => 'reenviar'))

      expect(revisado.review_status).to eq('needs_resend')
      expect(revisado.metadata[Autonomia::Agents::Source::RECOMENDACAO]).to eq('reenviar')
    end

    it 'keeps only the known codes of what is missing and drops the old list on a new review' do
      source.update!(metadata: source.metadata.merge(Autonomia::Agents::Source::FALTOU => ['horarios']))

      revisado = revisar(parecer('label' => 'boa', 'faltou' => %w[precos inventado precos]))

      expect(revisado.metadata[Autonomia::Agents::Source::FALTOU]).to eq(['precos'])
    end

    it 'drops the old list when the new review has nothing missing' do
      source.update!(metadata: source.metadata.merge(Autonomia::Agents::Source::FALTOU => ['horarios']))

      revisado = revisar(parecer('label' => 'otima', 'faltou' => []))

      expect(revisado.metadata).not_to have_key(Autonomia::Agents::Source::FALTOU)
    end

    # #3579 — decisão do Rodrigo (09/12/2026): a regra vale também para a Lia e os contratados (instrução mantida).
    context 'when the instruction is kept by the platform' do
      let(:lia) { Autonomia::Agents::Agent.create!(account: account, name: 'Lia', agent_type: 'insurance_quote') }
      let(:fonte_da_lia) do
        Autonomia::Agents::Source.create!(account: account, agent: lia, source_type: 'txt', status: :ready,
                                          sync_token: token, metadata: { 'chunk_count' => 1 })
      end

      def contratar!
        agent.update_columns(config: { 'contratado' => { 'modelo' => 'seguro_viagem_universal' } }) # rubocop:disable Rails/SkipsModelValidations
      end

      it 'accepts a weak but readable material of a hired agent, with what is missing' do
        contratar!
        revisado = revisar(parecer)

        expect(revisado.review_status).to eq('accepted')
        expect(revisado.review_label).to eq('fraca')
        expect(revisado.metadata[Autonomia::Agents::Source::FALTOU]).to eq(%w[precos prazos])
        expect(Autonomia::Agents::Material::Motivo.de(revisado)).to eq('aceito_com_aviso')
      end

      it 'accepts a weak but readable material of the Lia too' do
        expect(revisar(parecer, fonte: fonte_da_lia).review_status).to eq('accepted')
      end

      it 'still turns down a material with low confidence, for the hired agent and the Lia' do
        contratar!

        expect(revisar(parecer('confidence' => 'baixa')).review_status).to eq('needs_resend')
        expect(revisar(parecer('confidence' => 'baixa'), fonte: fonte_da_lia).review_status).to eq('needs_resend')
      end

      it 'still turns down an unreadable or empty material when the model asks for another one' do
        contratar!

        expect(revisar(parecer('recommendation' => 'reenviar', 'confidence' => 'baixa')).review_status).to eq('needs_resend')
        expect(revisar(parecer('recommendation' => 'reenviar'), fonte: fonte_da_lia).review_status).to eq('needs_resend')
      end
    end
  end
end
