# O texto de uma mensagem nossa no formato do WhatsApp, quando ela responde a uma lista ou a botões que chegaram (#3327).
# O atendente toca na opção e o título volta como texto; o sistema do outro lado pode comparar letra por letra. Por isso a
# linha igual a uma opção da mensagem citada sai como está: o conversor trocaria "1) Vendas" por "1. Vendas" e "*Vendas*"
# por "_Vendas_". As outras linhas, e toda mensagem que não responde a uma lista, passam pelo conversor, como sempre.
class Waha::RichNative::OptionReply
  # O editor marca a quebra de linha dentro do parágrafo (Shift+Enter) com uma barra no fim da linha.
  HARD_BREAK = '\\'.freeze

  def initialize(message, content)
    @message = message
    @content = content
  end

  def whatsapp_text
    return convert(@content) if titles.empty?
    return @content if titles.include?(@content)

    lines = @content.split("\n", -1)
    lines.chunk_while { |one, other| option?(one) == option?(other) }
         .map { |group| option?(group.first) ? literal(group) : converted(group) }.join("\n")
  end

  private

  def titles
    @titles ||= Waha::RichNative::Inbound::Options.titles(quoted)
  end

  def quoted
    id = @message.content_attributes.to_h['in_reply_to']
    @message.conversation.messages.find_by(id: id) if id.present?
  end

  def option?(line)
    titles.include?(line.delete_suffix(HARD_BREAK))
  end

  def literal(lines)
    lines.map { |line| line.delete_suffix(HARD_BREAK) }.join("\n")
  end

  # As linhas em branco em volta da opção ficam: o conversor as tira das pontas.
  def converted(lines)
    before = lines.take_while(&:blank?)
    after = lines.drop(before.size).reverse.take_while(&:blank?)
    text = lines[before.size...(lines.size - after.size)]
    [*before, *(convert(text.join("\n")) if text.any?), *after].join("\n")
  end

  def convert(text)
    Waha::RichNative::OutgoingHints.whatsapp_text(text, @message)
  end
end
