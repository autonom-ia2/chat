# O manual do Guia gravado na base de busca de uma conta, um trecho por fluxo (1 fluxo = 1 KnowledgeEntry): a busca
# devolve o fluxo inteiro, não pedaços. Saiu do `Seed` (#4082), que decide quando gravar.
#
# Cada fluxo leva também uma linha curta, com o título e as falas dele. O vetor do fluxo inteiro é feito sobretudo dos
# passos e cuidados, e as falas da pessoa se perdiam nele: a explicação certa ficava fora das 12 que o modelo lê. A linha
# só serve para achar: a busca põe no lugar dela o fluxo inteiro (`SecoesDosItens`).
#
# E outra linha com os pedidos de gente comum (`- falas:`, scripts/guide-map/falas.mjs), que diz com as palavras da pessoa o
# que o manual diz com as da tela. Separada, para uma não diluir a outra, e fora do fluxo que o modelo lê.
class Autonomia::Guide::ManualGravado
  # Entra na versão do manual (`Seed.kb_version`): mudou o jeito de gravar, os Guias de hoje são refeitos sozinhos.
  FORMATO = 'fluxo+linha-curta'.freeze
  FALAS = '- intent:'.freeze
  PEDIDOS = '- falas:'.freeze
  # Segundos por lote. Sem prazo, uma OpenAI lenta prenderia a pergunta que espera o preparo.
  PRAZO_DO_LOTE = 20
  # Cada fluxo vai com as duas linhas dele, então o triplo de textos por lote: o preparo faz as mesmas idas à IA de antes.
  TEXTOS_POR_LOTE = ::Autonomia::Agents::EmbeddingService::EMBED_BATCH_SIZE * 3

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
    desligados = dependentes.pluck(:id, :content).reject { |_id, trecho| ::Autonomia::Guide::FluxosLigados.ligado?(trecho) }
    @agent.knowledge_entries.where(id: desligados.map(&:first)).delete_all
  end

  private

  def gravado?(fluxos)
    @agent.knowledge_entries.ready.where.not(@coluna => nil).order(:chunk_index).pluck(:content) == trechos_de(fluxos).pluck(:content)
  end

  def gravar(fluxos)
    trechos = trechos_de(fluxos).sort_by { |trecho| [trecho[:metadata][:trecho_da_secao] || trecho[:chunk_index], trecho[:chunk_index]] }
    vetores = ::Autonomia::Agents::EmbeddingService.new(account: @account, model: @modelo, prazo: PRAZO_DO_LOTE)
                                                   .embed_batch(trechos.pluck(:content), por_lote: TEXTOS_POR_LOTE)
    fonte = garantir_fonte

    ::Autonomia::Agents::KnowledgeEntry.transaction do
      # Purga TODO o conhecimento do agente Guia (não só desta fonte): o Retriever lê todas as
      # entries ready do agente, então qualquer entry estranha/antiga (de um row adulterado) some.
      ::Autonomia::Agents::KnowledgeEntry.where(autonomia_agent_id: @agent.id).delete_all
      trechos.zip(vetores).each { |trecho, vetor| criar_trecho(fonte, trecho, vetor) if vetor.present? }
    end
  end

  # Os fluxos e, depois deles, as linhas curtas. `trecho_da_secao` é o fluxo que a busca devolve no lugar da linha.
  def trechos_de(fluxos)
    inteiros = fluxos.each_with_index.map do |fluxo, indice|
      { content: sem_os_pedidos(fluxo), chunk_index: indice, metadata: { source_type: 'md' } }
    end
    linhas = [FALAS, PEDIDOS].flat_map.with_index(1) do |campo, volta|
      fluxos.each_with_index.filter_map do |fluxo, indice|
        linha = linha_curta(fluxo, campo)
        next if linha.nil?

        { content: linha, chunk_index: (fluxos.size * volta) + indice,
          metadata: { source_type: 'md', material_type: 'item', trecho_da_secao: indice } }
      end
    end
    inteiros + linhas
  end

  def sem_os_pedidos(fluxo) = fluxo.lines(chomp: true).reject { |linha| linha.start_with?(PEDIDOS) }.join("\n")

  # Leva também o `depende_de` do fluxo: desligado o recurso, a linha sai junto (`tirar_desligados`).
  def linha_curta(fluxo, campo_das_falas)
    titulo, *campos = fluxo.lines(chomp: true)
    falas = campos.find { |campo| campo.start_with?(campo_das_falas) }
    return if falas.nil?

    dependencia = campos.find { |campo| campo.start_with?(::Autonomia::Guide::FluxosLigados::CAMPO) }
    [titulo.delete_prefix(::Autonomia::Guide::FluxosLigados::CABECALHO), falas.delete_prefix(campo_das_falas).strip, dependencia].compact.join("\n")
  end

  # Grava um trecho na coluna do modelo ativo (mesma regra do Ingestor). large -> halfvec
  # via SQL sanitizado (a gem neighbor não casta halfvec); small -> :embedding pela gem.
  def criar_trecho(fonte, dados, vetor)
    large = @coluna == ::Autonomia::Agents::Config::EMBEDDING_LARGE_COLUMN
    trecho = ::Autonomia::Agents::KnowledgeEntry.create!(
      autonomia_agent_id: @agent.id, account_id: @account.id, source_id: fonte.id,
      status: :ready, **dados, **(large ? {} : { embedding: vetor })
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
