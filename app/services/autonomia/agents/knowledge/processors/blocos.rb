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
# #3536 — o texto de cada bloco, e o de cada fileira com os títulos das colunas, gasta o orçamento dos blocos
# (Base#gastar!) enquanto monta. A tabela não perde texto: o título da coluna sem valor em fileira nenhuma entra uma vez,
# na primeira linha, e a tabela só com o cabeçalho vira um parágrafo com os títulos.
module Autonomia::Agents::Knowledge::Processors::Blocos
  ENTRE_CELULAS = Autonomia::Agents::Knowledge::Processors::PdfTabelas::ENTRE_CELULAS
  MAXIMO_DO_TITULO = 300
  MAXIMO_DO_TITULO_DA_COLUNA = 120
  NIVEL_MAXIMO = 9

  private

  def bloco_de_titulo(nivel, texto, **lugar)
    return bloco_de_paragrafo(texto, **lugar) unless cabe_no_titulo?(texto)

    { tipo: :titulo, nivel: nivel.clamp(0, NIVEL_MAXIMO), texto: gastar!(texto), **lugar }
  end

  def cabe_no_titulo?(texto)
    texto.length <= MAXIMO_DO_TITULO
  end

  def bloco_de_paragrafo(texto, **lugar)
    { tipo: :paragrafo, texto: gastar!(texto), **lugar }
  end

  def bloco_de_lista(itens, **lugar)
    { tipo: :paragrafo, texto: gastar!(itens.join("\n")), itens: itens, **lugar }
  end

  # Nil quando nada tem valor. A célula vazia fica fora da fileira, e as outras continuam com o título da própria coluna.
  # O cabeçalho que vira fileira entra uma vez por texto: a célula mesclada do DOCX vem repetida em cada coluna que cobre.
  def bloco_de_tabela(cabecalho, fileiras, **lugar)
    return bloco_de_tabela([], [cabecalho.uniq, *fileiras], **lugar) if cabecalho.any? { |titulo| titulo.to_s.length > MAXIMO_DO_TITULO_DA_COLUNA }

    linhas = fileiras.filter_map { |celulas| fileira_rotulada(cabecalho, celulas) }
    sem_valor = titulos_sem_valor(cabecalho, fileiras)
    return bloco_de_paragrafo(sem_valor, **lugar) if linhas.empty? && sem_valor

    itens = [sem_valor, *linhas].compact
    { tipo: :tabela, texto: itens.join("\n"), itens: itens, **lugar } if itens.any?
  end

  # Os títulos das colunas que não têm valor em fileira nenhuma (a coluna toda vazia, a tabela sem corpo), juntos; o
  # título que a célula mesclada repete em outra coluna com valor já está nas fileiras.
  def titulos_sem_valor(cabecalho, fileiras)
    com_valor = cabecalho.each_index.select { |coluna| fileiras.any? { |celulas| celulas[coluna].present? } }
                         .to_set { |coluna| cabecalho[coluna].to_s }
    cabecalho.map(&:to_s).compact_blank.uniq.reject { |titulo| com_valor.include?(titulo) }.join(ENTRE_CELULAS).presence
  end

  def fileira_rotulada(cabecalho, celulas)
    rotuladas = celulas.each_with_index.filter_map do |valor, coluna|
      next if valor.blank?

      titulo = cabecalho[coluna].to_s
      titulo.empty? ? valor : "#{titulo}: #{valor}"
    end
    gastar!(rotuladas.join(ENTRE_CELULAS)).presence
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
