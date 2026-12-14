# #3531 — o texto do arquivo em UTF-8. TXT, MD e CSV fora de UTF-8 (o salvo no Windows) vêm em Windows-1252; o scrub
# apagava todo acento ("Proteção" virava "Proteo"). A decisão é por linha: arquivo UTF-8 com um byte solto não vira
# mojibake inteiro, e os poucos bytes que nem o Windows-1252 define são descartados.
# #3618 — o "Unicode" do Bloco de Notas e o "Texto Unicode" do Excel são UTF-16: cada letra comum vem com um byte zero ao
# lado, o que passa por UTF-8 "válido" e saía como lixo ("P\0r\0o\0"), com o acento trocado. A ordem dos bytes vem da
# marca do começo do arquivo (BOM); sem ela, de que lado da letra caem os bytes zero (texto em UTF-8 ou Windows-1252 não
# tem byte zero). A marca do UTF-8 (o Bloco de Notas a põe) também sai do texto.
module Autonomia::Agents::Knowledge::Processors::TextoEmUtf8
  BOM_UTF8 = "\xEF\xBB\xBF".b.freeze
  BOM_UTF16 = { "\xFF\xFE".b.freeze => Encoding::UTF_16LE, "\xFE\xFF".b.freeze => Encoding::UTF_16BE }.freeze
  # Os primeiros bytes bastam para ver de que lado caem os zeros.
  AMOSTRA = 4096
  ZERO = 0
  # Texto latino em UTF-16 tem um zero a cada dois bytes; um zero solto num arquivo UTF-8 (lixo de cópia) não o torna
  # UTF-16. Abaixo de 1 zero a cada PROPORCAO_DE_ZEROS bytes, segue a leitura de antes.
  PROPORCAO_DE_ZEROS = 8
  # Os zeros de um lado pelo menos LADO_DOMINANTE vezes os do outro: no UTF-16 de texto latino, o outro lado não tem zero.
  LADO_DOMINANTE = 4

  private

  def utf8(bytes)
    bytes = bytes.b
    return utf16(bytes.byteslice(2..), BOM_UTF16[bytes.byteslice(0, 2)]) if BOM_UTF16.key?(bytes.byteslice(0, 2))

    if bytes.start_with?(BOM_UTF8)
      bytes = bytes.byteslice(BOM_UTF8.bytesize..)
    elsif (ordem = ordem_utf16(bytes))
      return utf16(bytes, ordem)
    end

    text = bytes.force_encoding(Encoding::UTF_8)
    return text if text.valid_encoding?

    text.each_line.map { |line| line.valid_encoding? ? line : from_windows1252(line) }.join
  end

  def utf16(bytes, ordem)
    bytes.force_encoding(ordem).encode(Encoding::UTF_8, invalid: :replace, undef: :replace, replace: '')
  end

  # UTF-16 sem marca: muitos bytes zero, quase todos de um lado só (o ímpar no little-endian, o do Windows; o par no
  # big-endian). Com poucos zeros, ou espalhados dos dois lados (binário, lixo), nil: segue a leitura de antes.
  def ordem_utf16(bytes)
    amostra = bytes.byteslice(0, AMOSTRA).bytes
    pares, impares = amostra.each_with_index.select { |byte, _| byte == ZERO }.partition { |_, indice| indice.even? }.map(&:size)
    return if (pares + impares).zero? || (pares + impares) * PROPORCAO_DE_ZEROS < amostra.size

    lado_dominante(pares, impares)
  end

  def lado_dominante(pares, impares)
    return Encoding::UTF_16LE if impares >= pares * LADO_DOMINANTE

    Encoding::UTF_16BE if pares >= impares * LADO_DOMINANTE
  end

  def from_windows1252(line)
    line.dup.force_encoding(Encoding::Windows_1252).encode(Encoding::UTF_8, invalid: :replace, undef: :replace, replace: '')
  end
end
