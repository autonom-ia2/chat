# #3531 — o texto do arquivo em UTF-8. TXT, MD e CSV fora de UTF-8 (o salvo no Windows) vêm em Windows-1252; o scrub
# apagava todo acento ("Proteção" virava "Proteo"). A decisão é por linha: arquivo UTF-8 com um byte solto não vira
# mojibake inteiro, e os poucos bytes que nem o Windows-1252 define são descartados.
module Autonomia::Agents::Knowledge::Processors::TextoEmUtf8
  private

  def utf8(bytes)
    text = bytes.dup.force_encoding(Encoding::UTF_8)
    return text if text.valid_encoding?

    text.each_line.map { |line| line.valid_encoding? ? line : from_windows1252(line) }.join
  end

  def from_windows1252(line)
    line.dup.force_encoding(Encoding::Windows_1252).encode(Encoding::UTF_8, invalid: :replace, undef: :replace, replace: '')
  end
end
