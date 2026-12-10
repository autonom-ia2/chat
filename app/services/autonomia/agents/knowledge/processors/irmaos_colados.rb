# #3618 — dois elementos lado a lado, sem nada entre eles no código da página (`<b>…esfria.</b><span>A mensagem…</span>`,
# o botão seguido do texto), que a folha de estilo costuma mostrar um embaixo do outro: o texto deles grudava
# ("esfria.A mensagem", "empresaNão sabe"). Ganham um espaço entre si quando a junção é de duas frases ou de dois rótulos:
# o da esquerda termina em pontuação de fim, ou o da direita começa por letra maiúscula. A palavra partida em duas
# marcações (`<b>Pal</b><i>avra</i>`) continua inteira. A decisão vem da árvore (quais nós se tocam) e de dois caracteres,
# sem ler o sentido do texto. Fora de <pre>, que guarda o texto como está.
#
# Cada filho é visto uma vez, com uma pilha em vez de recursão: a página de milhares de irmãos não custa tempo quadrático
# (um XPath com `following-sibling::node()[1]` levou 7 s para 8 mil irmãos e 2 min para 32 mil).
module Autonomia::Agents::Knowledge::Processors::IrmaosColados
  FIM_DE_FRASE = ['.', '!', '?', ':', ';', ',', ')', ']', '»', '”', '…'].to_set.freeze
  ESPACO = ' '.freeze

  private

  def separar_irmaos(doc)
    pilha = [doc.root].compact
    until pilha.empty?
      nodo = pilha.pop
      next if nodo.name == 'pre'

      separar_filhos(doc, nodo, pilha)
    end
  end

  # O texto (ou qualquer outro nó que não seja comentário) entre dois elementos já os separa como a página escreveu.
  def separar_filhos(doc, nodo, pilha)
    anterior = nil
    nodo.children.to_a.each do |filho|
      next if filho.comment?
      next anterior = nil unless filho.element?

      anterior.add_next_sibling(doc.create_text_node(ESPACO)) if anterior && colados?(anterior, filho)
      anterior = filho
      pilha << filho
    end
  end

  def colados?(esquerda, direita)
    ultimo = esquerda.text[-1]
    primeiro = direita.text[0]
    return false if ultimo.nil? || primeiro.nil? || ultimo.strip.empty? || primeiro.strip.empty?

    FIM_DE_FRASE.include?(ultimo) || maiuscula?(primeiro)
  end

  def maiuscula?(letra)
    letra != letra.downcase
  end
end
