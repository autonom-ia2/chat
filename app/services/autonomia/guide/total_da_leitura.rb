# Quantos itens existem no recorte que a leitura pediu (#4082, termo 1.2).
#
# A plataforma informa contagens da TELA, e algumas são feitas antes do filtro: a lista de conversas conta "minhas",
# "sem responsável" e "todas" juntas, para as abas, e só depois filtra por responsável. Lendo sempre `all_count`, o Guia
# respondia o total geral a "quantas conversas sem responsável?". Aqui se escolhe a contagem do filtro que foi pedido;
# quando a plataforma não tem uma, o total é nil: não saber é melhor do que dizer o número de outra pergunta.
class Autonomia::Guide::TotalDaLeitura
  # Como cada recurso chama o total dele. Eram só `count` e `all_count`, e com isso artigos, portais e mais seis telas
  # diziam "não sei quantos" com o número na mão.
  CHAVES = %w[count all_count total_count articles_count portals_count].freeze

  # As abas da lista de conversas.
  POR_RESPONSAVEL = { 'me' => 'mine_count', 'unassigned' => 'unassigned_count' }.freeze
  # As abas dos artigos. A API aceita o nome e o número da situação (`Article.statuses`).
  POR_SITUACAO_DO_ARTIGO = { 'draft' => 'draft_articles_count', '0' => 'draft_articles_count',
                             'published' => 'published_count', '1' => 'published_count',
                             'archived' => 'archived_articles_count', '2' => 'archived_articles_count' }.freeze

  # `filtros`: os parâmetros que foram na leitura. `vieram`: quantos itens a resposta trouxe.
  def initialize(dados, filtros: {}, vieram: nil)
    @meta = meta_de(dados)
    @filtros = (filtros || {}).to_h.transform_keys(&:to_s).transform_values(&:to_s)
    @vieram = vieram
  end

  # -> Integer, ou nil quando a plataforma não informou o total deste recorte.
  def valor
    return if @meta.nil?
    # Quem responde "tem mais" pode pôr em `count` só o tamanho da página (a busca de contatos). O `total_count` é total.
    return @meta['total_count'] if @meta.key?('has_more')
    return das_conversas if @meta.key?('all_count')
    return dos_artigos if @meta.key?('articles_count')

    CHAVES.filter_map { |chave| @meta[chave] }.first
  end

  # A plataforma disse que existe outra página, sem dizer quantos itens há nela.
  def tem_mais? = @meta.present? && @meta['has_more'] == true

  # A plataforma disse que esta é a última página.
  def ultima_pagina? = @meta.present? && @meta['has_more'] == false

  # Cortar sem dizer que cortou faz o modelo contar o pedaço. Quando a plataforma
  # informa o total, ele vai junto; quando não informa e sobrou coisa de fora, o
  # Guia diz que não sabe o total em vez de inventar um.
  # Quando a plataforma informa o total, ele vai junto e o modelo pode contar.
  # Quando NÃO informa, o silêncio é proibido: a lista pode ser uma página — a
  # API pagina de 15, de 25, depende do recurso — e ninguém aqui tem como saber
  # o tamanho da página. Usar o nosso teto de itens como sinal de "veio inteira"
  # era um proxy errado: subi o teto de 25 para 100 e o aviso sumiu sozinho,
  # fazendo o Guia entregar 25 de 30 avaliações como se fossem todas.
  def nota(mostrados)
    total = valor
    # Total e corte NUNCA se excluem. A versão anterior devolvia o total e
    # engolia o aviso: com 25 conversas na conta e 18 cabendo, o modelo ouvia
    # "total: 25", listava 18 e ninguém sabia das outras 7. É o defeito original
    # — contar a amostra — voltando por outra porta.
    cortou = mostrados < @vieram
    if total.present?
      return " [NOTA INTERNA, não repita: são #{total} no total, com os filtros desta leitura.]" unless cortou

      return " [NOTA INTERNA, não repita: são #{total} no total, com os filtros desta leitura, e só #{mostrados} couberam nesta " \
             'lista.]'
    end

    if cortou
      return " [NOTA INTERNA, não repita: vieram #{@vieram} e mostrei #{mostrados}; o resto ficou " \
             'de fora. A plataforma não informou o total.]'
    end

    if tem_mais?
      return " [NOTA INTERNA, não repita: vieram #{mostrados} nesta página e existem mais nas seguintes " \
             '(`pagina`). A plataforma não informou o total.]'
    end

    # Aqui a lista veio inteira do jeito que a plataforma entregou, e ela não
    # disse quantos existem. Duas versões anteriores erraram nas duas pontas:
    # uma proibia responder (e o Guia se recusava a dizer quantas caixas a
    # pessoa tem), a outra MANDAVA afirmar (e ele dizia "25" para quem tinha 30,
    # porque a plataforma tinha paginado sem avisar).
    #
    # O certo é dizer o que se sabe — quantos vieram — sem mandar tratar isso
    # como o total da conta. Quem lê decide como dizer.
    # A marca [NOTA INTERNA, não repita] existe porque o modelo estava PAPAGAIANDO
    # este texto na tela: a pessoa perguntava quantas caixas tinha e ouvia "a
    # consulta retornou 3; a plataforma não informou o total". Ela não fez
    # consulta nenhuma, fez uma pergunta — e "plataforma não informou" é a minha
    # encanação aparecendo na conversa dela.
    " [NOTA INTERNA, não repita: vieram #{mostrados} e estão todos aqui. " \
      'A plataforma não informou se existem outros.]'
  end

  # A lista desta página não coube numa leitura, e o resto se lê pedindo a parte seguinte.
  def nota_da_parte(resto)
    total = valor
    quantos = total.present? ? "são #{total} no total, com os filtros desta leitura; esta página tem #{@vieram}" : "esta página tem #{@vieram}"
    " [NOTA INTERNA, não repita: #{quantos}.#{resto}#{outras_paginas(total)}]"
  end

  private

  # A última parte é a última DESTA página, não da lista.
  def outras_paginas(total)
    ' Existem outras páginas depois desta (`pagina`).' if tem_mais? || (total.to_i > @vieram && !ultima_pagina? && primeira_pagina?)
  end

  def primeira_pagina? = @filtros['page'].to_i <= 1

  # Procura no nível em que a lista mora, não só no topo: em notificações e conversas o `meta` fica dentro de `data`.
  def meta_de(dados)
    return unless dados.is_a?(Hash)
    return dados['meta'] if dados['meta'].is_a?(Hash)

    meta_de(dados['payload'] || dados['data'])
  end

  def das_conversas
    # Com texto procurado, a plataforma conta só a página que devolveu.
    return if @filtros['q'].present?
    # "Mudou nos últimos N segundos" entra depois da contagem, e a lista vem inteira, sem página.
    return @vieram if @filtros['updated_within'].present?

    responsavel = @filtros['assignee_type']
    return com_responsavel if responsavel == 'assigned'

    @meta[POR_RESPONSAVEL.fetch(responsavel, 'all_count')]
  end

  # O complemento da aba "sem responsável", para as duas respostas somarem o total que a tela mostra.
  def com_responsavel = @meta['assigned_count'] || (@meta['all_count'].to_i - @meta['unassigned_count'].to_i)

  def dos_artigos = @meta[POR_SITUACAO_DO_ARTIGO.fetch(@filtros['status'], 'articles_count')]
end
