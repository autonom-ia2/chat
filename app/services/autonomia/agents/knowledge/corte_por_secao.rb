# #1431 (F1) — o corte por seção. Recebe os blocos que o processor leu da estrutura do próprio formato (título com nível,
# parágrafo, página) e devolve os trechos no formato do Chunker#chunks_with_metadata, mais as páginas.
#
# - Uma seção é tudo o que vem sob um título, até o próximo título do mesmo nível ou acima.
# - Seção até MAXIMO caracteres vira um trecho só; maior, divide por parágrafo, e o último parágrafo de um trecho abre o
#   seguinte (a resposta que cruza a divisa cabe inteira num dos dois).
# - Seção com corpo abaixo de PISO se junta à irmã seguinte (mesmo pai), com o título dela no texto: a definição de duas
#   linhas não vira trecho sozinha. A que recebe põe o próprio título no começo do trecho da seção (#2786), depois do
#   corte: o primeiro pedaço pode passar do MAXIMO pelo tamanho desse título, o que não muda nada na busca.
# - Cada trecho começa pelo caminho (Documento › Seção › Subseção), que vai ao embedding: é ele que faz "franquia" achar
#   o trecho da seção FRANQUIA. As páginas do trecho vão ao metadado (`paginas_do_trecho`), não ao texto. A chave
#   `paginas` é outra coisa: a seção de 25 páginas do material grande, que o Ingestor põe (ResumoPorSecao e Revisor
#   leem por ela).
# - PR 1b: na seção longa (acima de ITENS_ACIMA), cada item (o item de lista, o verbete do glossário, que o processor
#   marca em `itens`) também vira trecho, com o mesmo caminho; a fileira da tabela, sempre. Na medida da F1 eles ficavam
#   diluídos no trecho da seção inteira e a busca não os achava (docs/audit/2026-11-08-rag-v2-f1/medida-f1.md). O trecho
#   de item serve só para achar: leva em `trecho_da_secao` o índice do trecho da seção que o contém, e é este que a busca
#   devolve (Retriever); quem lê o material inteiro o ignora (KnowledgeEntry.do_material). O item curto (o termo antes da
#   definição) entra no seguinte, e a abertura mais recente da seção, a linha que termina em dois-pontos ("estarão
#   excluídas da cobertura:"), vai junto de cada item seguinte do mesmo parágrafo, para o item não perder o sentido. A tabela entra no trecho
#   da seção com as fileiras já com o cabeçalho de cada coluna, e a maior que o máximo divide entre fileiras.
# - PR 2b (#3536): o bloco `sozinho` (o grupo de fileiras da planilha) é um trecho só, sem juntar com o vizinho nem abrir o
#   seguinte, e cada fileira dele vira trecho de item que devolve o grupo; o bloco `sem_item` (o retrato da tabela e as
#   linhas soltas da planilha) não vira trecho de item. As linhas da planilha que o trecho
#   cobre (`linhas` do bloco) vão ao metadado do trecho, como as páginas.
# - #3543: no site lido inteiro, cada página é uma seção de topo (título de nível 0) cujos blocos levam o `endereco` dela;
#   ele vai ao metadado de cada trecho da página, e a página pequena não se junta à seguinte (seria outro endereço).
# Nada aqui lê o texto da pessoa: a estrutura vem do formato.
class Autonomia::Agents::Knowledge::CortePorSecao
  # ~400 tokens em português (desenho da F1, docs/audit/2026-11-08-rag-v2-f1/desenho-f1.md).
  MAXIMO = 1600
  # ~60 tokens: abaixo disso a seção se junta à irmã seguinte.
  PISO = 240
  SEPARADOR = ' › '.freeze
  FIM_DE_FRASE = '. '.freeze
  # Seção com corpo acima disto dá também um trecho por item.
  ITENS_ACIMA = 600
  # Item abaixo disto (o termo do glossário) entra no começo do seguinte.
  MINIMO_DO_ITEM = 60
  # A abertura da lista vai junto de cada item até este tamanho.
  MAXIMO_DA_ABERTURA = 400
  ABRE_LISTA = ':'.freeze

  # #3536 — o orçamento: o texto lido pode crescer até AMPLIACAO_MAXIMA vezes (o caminho em cada trecho, a fileira com os
  # títulos das colunas, o item junto do trecho da seção), e nunca fica abaixo do PISO_DO_ORCAMENTO.
  AMPLIACAO_MAXIMA = 20
  PISO_DO_ORCAMENTO = 200_000

  Secao = Struct.new(:caminho, :paragrafos, :id, :pagina, :endereco, keyword_init: true)
  # #3536 — o texto montado passou do orçamento (caracteres) de quem chamou: quem monta para ali, sem montar o resto.
  class AcimaDoOrcamento < StandardError; end

  include Juncao

  # O orçamento para o texto lido com este tamanho: o mesmo no processor (os blocos) e no Ingestor (os trechos).
  def self.orcamento_para(tamanho)
    [tamanho * AMPLIACAO_MAXIMA, PISO_DO_ORCAMENTO].max
  end

  # `orcamento`: o máximo de caracteres somando todos os trechos, conferido trecho a trecho enquanto o corte monta;
  # passou, AcimaDoOrcamento, antes de montar o trecho seguinte. Sem ele, sem teto.
  def initialize(blocos, documento:, maximo: MAXIMO, orcamento: nil)
    @blocos = blocos
    @documento = documento
    @maximo = maximo
    @orcamento = orcamento
  end

  def trechos
    @gasto = 0
    juntar_pequenas(secoes).each_with_object([]) do |secao, lista|
      da_secao = trechos_da(secao)
      pais = PaiDoItem.new(da_secao, lista.size)
      lista.concat(da_secao)
      lista.concat(trechos_dos_itens(secao).map { |item| pais.ligar(item) })
    end
  end

  private

  def gastar!(texto)
    @gasto += texto.length
    raise AcimaDoOrcamento, "#{@gasto} caracteres, orçamento de #{@orcamento}" if @orcamento && @gasto > @orcamento

    texto
  end

  # As seções na ordem do documento. O texto antes do primeiro título fica sob o nome do documento.
  def secoes
    titulos = []
    lista = [Secao.new(caminho: [], paragrafos: [], id: 's0')]
    @blocos.each do |bloco|
      next lista.last.paragrafos << bloco unless bloco[:tipo] == :titulo

      titulos.pop while titulos.any? && titulos.last[:nivel] >= bloco[:nivel]
      titulos << bloco
      lista << Secao.new(caminho: titulos.pluck(:texto), paragrafos: [], id: "s#{lista.size}", pagina: bloco[:pagina],
                         endereco: bloco[:endereco])
    end
    com_titulos_soltos(lista).reject { |secao| secao.paragrafos.empty? }
  end

  # Título sem nada embaixo e que não abre subseção (o seguinte não é mais fundo) é conteúdo lido como título — o item
  # de lista curto em negrito, por exemplo. O texto dele vira o corpo da própria seção, para não sumir.
  def com_titulos_soltos(lista)
    lista.each_with_index.map do |secao, indice|
      seguinte = lista[indice + 1]
      next secao unless secao.paragrafos.empty? && secao.caminho.any?
      next secao if seguinte && seguinte.caminho.size > secao.caminho.size

      secao.class.new(**secao.to_h, paragrafos: [{ tipo: :paragrafo, texto: secao.caminho.last, pagina: secao.pagina, titulo_solto: true }])
    end
  end

  def trechos_da(secao)
    grupos(pedacos(secao.paragrafos)).map do |grupo|
      paginas = faixa(grupo.flat_map { |paragrafo| [paragrafo[:pagina], paragrafo[:pagina_fim]] })
      com_linhas(trecho(secao, grupo.pluck(:texto).join("\n\n"), paginas, 'secao'), grupo)
    end
  end

  # O trecho de item começa só pelo título da seção dele: o caminho inteiro, igual em todos os itens, pesava mais que o
  # item curto na busca. O metadado leva o caminho inteiro nos dois.
  def trecho(secao, corpo, paginas, tipo)
    caminho = [@documento.presence, *secao.caminho].compact
    rotulo = tipo == 'item' ? secao.caminho.last : caminho.join(SEPARADOR)
    { text: gastar!([rotulo.presence, corpo].compact.join("\n\n")), paginas: paginas,
      metadata: { section_heading: secao.caminho.last, material_type: tipo, char_span: corpo.length,
                  keywords: Autonomia::Agents::Knowledge::Chunker.keywords_for("#{secao.caminho.last} #{corpo}"),
                  caminho: caminho, secao_id: secao.id, **{ endereco: secao.endereco }.compact } }
  end

  def com_linhas(trecho, grupo)
    linhas = faixa(grupo.flat_map { |paragrafo| Array(paragrafo[:linhas]) })
    linhas ? trecho.merge(metadata: trecho[:metadata].merge(linhas: linhas)) : trecho
  end

  def trechos_dos_itens(secao)
    itens = com_aberturas(juntar_curtos(unidades(secao)))
    return [] if itens.size < 2

    itens.flat_map do |abertura, item|
      fatias(item[:texto]).map do |texto|
        trecho(secao, [abertura, texto].compact.join("\n"), faixa([item[:pagina]]), 'item').merge(nucleo: texto)
      end
    end
  end

  # [primeira, última] página; nil no formato sem página (DOCX, MD, JSON), em vez de [nil, nil].
  def faixa(paginas)
    paginas.compact.minmax if paginas.compact.any?
  end

  # [abertura, item]: cada item com a abertura do mesmo parágrafo. A abertura não vira item (está no trecho da seção), e a
  # fileira da tabela vai sem ela (tem o cabeçalho).
  def com_aberturas(itens)
    abertura = nil
    itens.each_with_object([]) do |item, lista|
      next abertura = item.slice(:texto, :paragrafo) if item[:abertura]

      do_paragrafo = abertura && abertura[:paragrafo] == item[:paragrafo] && !item[:fileira]
      lista << [do_paragrafo ? abertura[:texto] : nil, item]
    end
  end

  # Os itens da seção, na ordem: a fileira da tabela sempre; o item do parágrafo só na seção longa. Parágrafo sem itens
  # marcados é um item só. O bloco `sem_item` fica de fora.
  def unidades(secao)
    longa = tamanho(secao.paragrafos) > ITENS_ACIMA
    com_itens(secao.paragrafos).flat_map do |paragrafo, indice|
      base = { pagina: paragrafo[:pagina], paragrafo: indice }
      next paragrafo[:itens].map { |texto| base.merge(texto: texto, fileira: true) } if paragrafo[:tipo] == :tabela
      next [] unless longa

      (paragrafo[:itens] || [paragrafo[:texto]]).map { |texto| base.merge(texto: texto, abertura: abertura?(texto)) }
    end
  end

  # Os parágrafos que podem ter item, com o índice de cada um na seção.
  def com_itens(paragrafos)
    paragrafos.each_with_index.reject { |paragrafo, _| paragrafo[:sem_item] }
  end

  def abertura?(texto)
    texto.end_with?(ABRE_LISTA) && texto.length <= MAXIMO_DA_ABERTURA
  end

  # O item curto entra no começo do seguinte do mesmo parágrafo, uma vez só; o último fica, mesmo curto. A fileira de
  # tabela e a abertura não se juntam, nem o item curto à abertura seguinte (ele viraria abertura).
  def juntar_curtos(unidades)
    guardado = nil
    unidades.each_with_index.filter_map do |unidade, indice|
      unidade = unidade.merge(texto: "#{guardado[:texto]}\n#{unidade[:texto]}") if guardado
      juntar = guardado.nil? && juntavel?(unidade, unidades[indice + 1])
      guardado = juntar ? unidade : nil
      unidade unless juntar
    end
  end

  def juntavel?(unidade, seguinte)
    curto?(unidade) && seguinte.present? && seguinte[:paragrafo] == unidade[:paragrafo] && !seguinte[:abertura]
  end

  def curto?(unidade)
    !unidade[:fileira] && !unidade[:abertura] && unidade[:texto].length < MINIMO_DO_ITEM
  end

  # Parágrafo maior que o máximo vira vários, cortados no fim de frase (ou no espaço), nunca no meio da palavra. A tabela
  # divide entre fileiras.
  def pedacos(paragrafos)
    paragrafos.flat_map do |paragrafo|
      textos = paragrafo[:tipo] == :tabela ? partes_da_tabela(paragrafo) : fatias(paragrafo[:texto])
      textos = ["#{paragrafo[:titulo]}\n#{textos.first}", *textos.drop(1)] if paragrafo[:titulo]
      textos.map { |texto| paragrafo.merge(texto: texto) }
    end
  end

  # A tabela maior que o máximo vira partes de fileiras inteiras (cada fileira já traz o cabeçalho das colunas).
  def partes_da_tabela(tabela)
    return [tabela[:texto]] if tabela[:texto].length <= @maximo

    partes = tabela[:itens].each_with_object([[]]) do |fileira, grupos|
      grupos << [] if grupos.last.any? && grupos.last.sum(&:length) + grupos.last.size + fileira.length > @maximo
      grupos.last << fileira
    end
    partes.map { |fileiras| fileiras.join("\n") }
  end

  def fatias(texto)
    resto = texto.strip
    partes = []
    while resto.length > @maximo
      corte = ponto_de_corte(resto)
      partes << resto[0...corte].strip
      resto = resto[corte..].strip
    end
    partes << resto
  end

  def ponto_de_corte(texto)
    janela = texto[0...@maximo]
    fim_de_frase = janela.rindex(FIM_DE_FRASE)
    return fim_de_frase + 1 if fim_de_frase&.positive?

    janela.rindex(' ') || @maximo
  end

  # Grupos de parágrafos até o máximo; o último parágrafo de um grupo abre o seguinte. O `sozinho` é um grupo só dele.
  def grupos(paragrafos)
    lista = [[]]
    paragrafos.each do |paragrafo|
      atual = lista.last
      if atual.any? && (separado?(atual.last, paragrafo) || tamanho(atual + [paragrafo]) > @maximo)
        anterior = atual.last
        lista << (!separado?(anterior, paragrafo) && tamanho([anterior, paragrafo]) <= @maximo ? [anterior] : [])
      end
      lista.last << paragrafo
    end
    lista
  end

  def separado?(anterior, paragrafo)
    anterior[:sozinho] || paragrafo[:sozinho]
  end

  def tamanho(grupo)
    grupo.sum { |paragrafo| paragrafo[:texto].length } + ((grupo.size - 1) * 2)
  end
end
