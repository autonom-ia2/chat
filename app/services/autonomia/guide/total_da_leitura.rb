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

  private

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
