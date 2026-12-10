# #3618 — dois elementos lado a lado, sem nada entre eles no código da página (`<b>…esfria.</b><span>A mensagem…</span>`,
# o botão seguido do texto), que a folha de estilo costuma mostrar um embaixo do outro: o texto deles grudava
# ("esfria.A mensagem", "empresaNão sabe"). Ganham um espaço entre si quando a junção é de duas frases ou de dois rótulos:
# o da direita começa por letra maiúscula, ou começa por letra e o da esquerda termina em pontuação de fim. A palavra
# partida em duas marcações (`<b>Pal</b><i>avra</i>`) e o número (`<b>1.</b><i>50</i>`) continuam inteiros. A decisão vem
# da árvore (quais nós se tocam) e de dois caracteres, sem ler o sentido do texto. Fora de <pre>, que guarda o texto como
# está. Risco aceito: a marca escrita em duas marcações com maiúscula no meio (`<b>Chat</b><i>GPT</i>`) ganha o espaço.
#
# Tempo linear: o primeiro e o último caractere de cada nó saem numa passada só, de baixo para cima, e cada filho é visto
# uma vez (um XPath com `following-sibling::node()[1]` levou 7 s para 8 mil irmãos e 2 min para 32 mil; ler o `.text` de
# cada par materializava a subárvore de novo a cada nível).
module Autonomia::Agents::Knowledge::Processors::IrmaosColados
  FIM_DE_FRASE = ['.', '!', '?', ':', ';', ',', ')', ']', '»', '”', '…'].to_set.freeze
  ESPACO = ' '.freeze

  private

  def separar_irmaos(doc)
    return if doc.root.nil?

    pontas = pontas_do_texto(doc.root)
    pilha = [doc.root]
    until pilha.empty?
      nodo = pilha.pop
      next if nodo.name == 'pre'

      separar_filhos(doc, nodo, pilha, pontas)
    end
  end

  # { nó => [primeiro, último] caractere do texto dele }, dos filhos para o pai (o traverse visita os filhos antes).
  def pontas_do_texto(raiz)
    pontas = {}.compare_by_identity
    raiz.traverse do |nodo|
      pontas[nodo] = nodo.text? || nodo.cdata? ? pontas_de(nodo.content) : pontas_dos_filhos(nodo, pontas)
    end
    pontas
  end

  def pontas_de(texto)
    [texto[0], texto[-1]] unless texto.empty?
  end

  def pontas_dos_filhos(nodo, pontas)
    com_texto = nodo.children.filter_map { |filho| pontas[filho] unless filho.comment? }
    [com_texto.first[0], com_texto.last[1]] if com_texto.any?
  end

  # O texto (ou qualquer outro nó que não seja comentário) entre dois elementos já os separa como a página escreveu.
  def separar_filhos(doc, nodo, pilha, pontas)
    anterior = nil
    nodo.children.to_a.each do |filho|
      next if filho.comment?
      next anterior = nil unless filho.element?

      anterior.add_next_sibling(doc.create_text_node(ESPACO)) if anterior && colados?(pontas[anterior], pontas[filho])
      anterior = filho
      pilha << filho
    end
  end

  def colados?(esquerda, direita)
    return false if esquerda.nil? || direita.nil?

    ultimo = esquerda[1]
    primeiro = direita[0]
    return false if ultimo.strip.empty? || !letra?(primeiro)

    maiuscula?(primeiro) || FIM_DE_FRASE.include?(ultimo)
  end

  def letra?(caractere)
    caractere.upcase != caractere.downcase
  end

  def maiuscula?(letra)
    letra != letra.downcase
  end
end
