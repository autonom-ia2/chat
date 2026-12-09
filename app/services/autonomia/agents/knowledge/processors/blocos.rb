# #1431 (F1, PR 2a #3536) — as peças comuns dos blocos que os formatos entregam ao corte por seção
# (Knowledge::CortePorSecao), no mesmo formato dos blocos do PDF:
# - título: { tipo: :titulo, nivel:, texto: }
# - parágrafo: { tipo: :paragrafo, texto: }; a lista é um parágrafo com um item por entrada (`itens`), que o corte faz
#   virar trecho próprio na seção longa;
# - tabela: { tipo: :tabela, texto:, itens: } com cada fileira como "Coluna: valor | Coluna: valor", como no PdfTabelas.
# O lugar de cada bloco (a página, o número do slide) vai junto, quando o formato tem um.
# Os tetos valem para o arquivo que chega de fora: o título vai ao caminho de cada trecho da seção, e o título da coluna a
# cada fileira da tabela. O título longo demais é conteúdo (parágrafo), e a tabela com título de coluna longo demais fica
# sem rótulos, com a primeira fileira junto das outras: nada some, nada se repete. O nível passa de NIVEL_MAXIMO só no
# arquivo feito para isso (o Word vai até o título 9; o JSON, até 100 chaves dentro de chaves): o título mais fundo
# fica nesse nível, irmão do anterior, e o caminho não passa de 10 títulos.
module Autonomia::Agents::Knowledge::Processors::Blocos
  ENTRE_CELULAS = Autonomia::Agents::Knowledge::Processors::PdfTabelas::ENTRE_CELULAS
  MAXIMO_DO_TITULO = 300
  MAXIMO_DO_TITULO_DA_COLUNA = 120
  NIVEL_MAXIMO = 9

  private

  def bloco_de_titulo(nivel, texto, **lugar)
    return bloco_de_paragrafo(texto, **lugar) unless cabe_no_titulo?(texto)

    { tipo: :titulo, nivel: nivel.clamp(0, NIVEL_MAXIMO), texto: texto, **lugar }
  end

  def cabe_no_titulo?(texto)
    texto.length <= MAXIMO_DO_TITULO
  end

  def bloco_de_paragrafo(texto, **lugar)
    { tipo: :paragrafo, texto: texto, **lugar }
  end

  def bloco_de_lista(itens, **lugar)
    { tipo: :paragrafo, texto: itens.join("\n"), itens: itens, **lugar }
  end

  # Nil quando nenhuma fileira tem valor. A célula vazia fica fora da fileira, e as outras continuam com o título da
  # própria coluna. O cabeçalho que vira fileira entra uma vez por texto: a célula mesclada do DOCX vem repetida em cada
  # coluna que cobre.
  def bloco_de_tabela(cabecalho, fileiras, **lugar)
    return bloco_de_tabela([], [cabecalho.uniq, *fileiras], **lugar) if cabecalho.any? { |titulo| titulo.to_s.length > MAXIMO_DO_TITULO_DA_COLUNA }

    itens = fileiras.filter_map { |celulas| fileira_rotulada(cabecalho, celulas) }
    { tipo: :tabela, texto: itens.join("\n"), itens: itens, **lugar } if itens.any?
  end

  def fileira_rotulada(cabecalho, celulas)
    rotuladas = celulas.each_with_index.filter_map do |valor, coluna|
      next if valor.blank?

      titulo = cabecalho[coluna].to_s
      titulo.empty? ? valor : "#{titulo}: #{valor}"
    end
    rotuladas.join(ENTRE_CELULAS).presence
  end

  # A lista que vem logo depois do parágrafo que a abre (o que termina em dois-pontos, "Leve estes documentos:") leva esse
  # parágrafo como primeiro item: é assim que o corte por seção põe a abertura junto de cada item, como no PDF, onde as
  # duas coisas já chegam no mesmo parágrafo. A regra da abertura é a do próprio corte.
  def acrescentar_lista(blocos, itens, **lugar)
    return if itens.empty?

    itens = [blocos.pop[:texto], *itens] if abre_a_lista?(blocos.last)
    blocos << bloco_de_lista(itens, **lugar)
  end

  def abre_a_lista?(bloco)
    corte = Autonomia::Agents::Knowledge::CortePorSecao
    bloco.present? && bloco[:tipo] == :paragrafo && bloco[:itens].nil? &&
      bloco[:texto].end_with?(corte::ABRE_LISTA) && bloco[:texto].length <= corte::MAXIMO_DA_ABERTURA
  end
end
