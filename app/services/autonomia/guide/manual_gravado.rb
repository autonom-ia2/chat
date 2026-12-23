# O manual do Guia gravado na base de busca de uma conta, um trecho por fluxo (1 fluxo = 1 KnowledgeEntry): a busca
# devolve o fluxo inteiro, não pedaços. Saiu do `Seed` (#4082), que decide quando gravar.
class Autonomia::Guide::ManualGravado
  # Segundos por lote. Sem prazo, uma OpenAI lenta prenderia a pergunta que espera o preparo.
  PRAZO_DO_LOTE = 20

  def initialize(account:, agent:)
    @account = account
    @agent = agent
    # B1 — o Guia grava na MESMA tabela e é lido pelo MESMO Retriever (que usa o modelo GLOBAL).
    # Resolve o modelo 1x e escreve na coluna dele (small->:embedding | large->:embedding_large
    # halfvec), igual ao Ingestor — senão, no cutover 3-large, o Guia embedaria 3072 contra
    # vector(1536) e/ou ficaria sem embedding_large (retrieval do Guia vazio).
    @modelo = ::Autonomia::Agents::Config.active_embedding_model
    @coluna = ::Autonomia::Agents::Config.embedding_column(@modelo)
  end

  # Mudou só a instrução: o manual gravado é o mesmo, e refazê-lo gastaria a IA da conta à toa.
  def garantir(fluxos)
    gravar(fluxos) unless gravado?(fluxos)
  end

  # Enquanto o manual novo não fica pronto, o anterior não ensina a abrir o que a instalação desligou (#3960). -> quantos saíram.
  def tirar_desligados
    dependentes = @agent.knowledge_entries.where('content LIKE ?', "%\n#{::Autonomia::Guide::FluxosLigados::CAMPO}%")
    desligados = dependentes.pluck(:id, :content).reject { |_id, fluxo| ::Autonomia::Guide::FluxosLigados.ligado?(fluxo) }
    @agent.knowledge_entries.where(id: desligados.map(&:first)).delete_all
  end

  private

  def gravado?(fluxos)
    @agent.knowledge_entries.ready.where.not(@coluna => nil).order(:chunk_index).pluck(:content) == fluxos
  end

  def gravar(fluxos)
    vetores = ::Autonomia::Agents::EmbeddingService.new(account: @account, model: @modelo, prazo: PRAZO_DO_LOTE).embed_batch(fluxos)
    fonte = garantir_fonte

    ::Autonomia::Agents::KnowledgeEntry.transaction do
      # Purga TODO o conhecimento do agente Guia (não só desta fonte): o Retriever lê todas as
      # entries ready do agente, então qualquer entry estranha/antiga (de um row adulterado) some.
      ::Autonomia::Agents::KnowledgeEntry.where(autonomia_agent_id: @agent.id).delete_all
      fluxos.each_with_index do |fluxo, indice|
        criar_trecho(fonte, fluxo, vetores[indice], indice) if vetores[indice].present?
      end
    end
  end

  # Grava um trecho na coluna do modelo ativo (mesma regra do Ingestor). large -> halfvec
  # via SQL sanitizado (a gem neighbor não casta halfvec); small -> :embedding pela gem.
  def criar_trecho(fonte, fluxo, vetor, indice)
    large = @coluna == ::Autonomia::Agents::Config::EMBEDDING_LARGE_COLUMN
    trecho = ::Autonomia::Agents::KnowledgeEntry.create!(
      autonomia_agent_id: @agent.id, account_id: @account.id, source_id: fonte.id,
      content: fluxo, chunk_index: indice, status: :ready, metadata: { source_type: 'md' },
      **(large ? {} : { embedding: vetor })
    )
    return unless large

    # rubocop:disable Rails/SkipsModelValidations -- o model não casta halfvec
    ::Autonomia::Agents::KnowledgeEntry.where(id: trecho.id)
                                       .update_all(['embedding_large = ?::halfvec', "[#{vetor.join(',')}]"])
    # rubocop:enable Rails/SkipsModelValidations
  end

  def garantir_fonte
    fonte = @agent.sources.where("metadata->>'guide_scope' = 'product'").first ||
            @agent.sources.create!(account: @account, source_type: 'md', kind: :knowledge,
                                   reference: 'guia-produto.md', metadata: { 'guide_scope' => 'product' })
    # Fonte de SISTEMA (conteúdo nosso, confiável): vai direto a ready + accepted, sem passar pela
    # IA Revisora — o Retriever exclui needs_review, então um KB de sistema precisa ser accepted.
    fonte.update!(status: :ready, review_status: 'accepted', error: nil)
    fonte
  end
end
