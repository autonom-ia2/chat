# O ARQUIVO QUE O CLIENTE MANDOU NA CONVERSA, LIDO (#3991), para o `Operate::MessageMedia`: o texto pelo leitor da base de
# conhecimento do formato (`FormatosDaConversa`), ou o aviso com o caminho que o agente oferece ao cliente. O Word, a planilha e o
# texto lidos ficam no anexo (`LeituraDoArquivo`): o turno seguinte não baixa de novo. O PDF segue como era. Na Lia, nada de aviso.
class Autonomia::Agents::Operate::ArquivoDaConversa
  Config = Autonomia::Agents::Config
  Formatos = Autonomia::Agents::Operate::FormatosDaConversa
  LeituraDoArquivo = Autonomia::Agents::Operate::LeituraDoArquivo
  Processors = Autonomia::Agents::Knowledge::Processors

  # O fim da mensagem do leitor que parou no teto dele ('docx_too_large', 'xlsx_too_large', ...): o arquivo é grande, não quebrado.
  GRANDE_DEMAIS = '_too_large'.freeze
  # O que é do arquivo (não abriu, não é o que diz ser): fica gravado, e o turno seguinte dá o mesmo aviso sem baixar de novo.
  ILEGIVEL = [Processors::Base::ExtractionError, Zip::Error].freeze
  # O que passa ou é nosso: o arquivo ainda subindo para o storage quando o turno roda, e o leitor que falta no servidor (o
  # `UnsupportedFormat` dos processors é sempre `*_unavailable`, a gem ausente). Não culpa o arquivo nem fica gravado: o turno
  # seguinte tenta de novo, como no leitor de mídia do CRM.
  PASSAGEIRA = [ActiveStorage::FileNotFoundError, Processors::Base::UnsupportedFormat].freeze

  def initialize(agent)
    @agent = agent
  end

  # -> { name:, text:, checksum: }, o aviso, ou nil (na Lia). NFC porque o texto sai decomposto: o `ô` de "bônus" vem como `o` +
  # acento, e uma busca por "bônus" não casa — medido na apólice real de 04/09. `checksum` é a identidade do CONTEÚDO (calculada no
  # upload): quem lê depois — o especialista — sabe o que já entrou neste turno sem comparar nome de arquivo.
  def ler(attachment)
    guardada(attachment) || lido(attachment)
  rescue *ILEGIVEL => e
    # Documento ilegível não derruba o turno: o agente recebe o aviso e pede o caminho. NUNCA loga o conteúdo — é a apólice de
    # uma pessoa.
    Rails.logger.warn("[autonomia][operate] document_extract_failed agent=#{@agent&.id} #{e.class}")
    nao_leu(attachment, e.message.to_s.end_with?(GRANDE_DEMAIS) ? :grande : :nao_abriu)
  rescue *PASSAGEIRA => e
    Rails.logger.warn("[autonomia][operate] document_extract_later agent=#{@agent&.id} #{e.class}")
    aviso(attachment, :nao_leu_agora)
  rescue StandardError => e
    # O que não é do arquivo (o código, o storage fora do ar) não vira "arquivo corrompido" para o cliente.
    Rails.logger.error("[autonomia][operate] document_extract_error agent=#{@agent&.id} #{e.class}")
    aviso(attachment, :nao_leu_agora)
  end

  # O aviso no lugar do arquivo que não foi lido, com a identidade do conteúdo; nil na Lia (lá, como antes, nada).
  def aviso(attachment, motivo)
    return if Formatos.lia?(@agent)

    blob = attachment.file.blob
    { name: blob.filename.to_s, text: Formatos::AVISOS.fetch(motivo), checksum: blob.checksum, aviso: true }
  end

  private

  def lido(attachment)
    text = processor(attachment).extract.to_s.unicode_normalize(:nfc).strip
    return nao_leu(attachment, :sem_texto) if text.blank?

    guardar(attachment, texto: text)
    documento(attachment, text)
  end

  # O Word, a planilha e o texto já lidos num turno anterior: o documento ou o aviso, sem baixar.
  def guardada(attachment)
    return if pdf?(attachment)

    leitura = LeituraDoArquivo.guardada(attachment)
    return if leitura.nil?

    leitura[:motivo] ? aviso(attachment, leitura[:motivo]) : documento(attachment, leitura[:text])
  end

  def documento(attachment, text)
    blob = attachment.file.blob
    { name: blob.filename.to_s, text: Config.truncate_text(text, Config::MAX_DOCUMENT_CHARS), checksum: blob.checksum }
  end

  def nao_leu(attachment, motivo)
    guardar(attachment, motivo: motivo)
    aviso(attachment, motivo)
  end

  def guardar(attachment, **leitura)
    LeituraDoArquivo.guardar(attachment, **leitura) unless pdf?(attachment)
  end

  def pdf?(attachment)
    formato(attachment) == 'pdf'
  end

  def formato(attachment)
    Formatos.formato(attachment.file.blob, @agent)
  end

  # `ocr: false` é o que separa o PDF deste caminho do da base de conhecimento. O OCR rasteriza página por página a 300 DPI: um
  # escaneado de 5 MB são dezenas de páginas e centenas de segundos, dentro de um turno que tem 120s de teto e um cliente
  # esperando. Sem camada de texto, o documento não é lido e o agente pede uma foto, que ele vê. Os outros formatos não têm OCR.
  # Fora da base (sem `blocos=`), nenhum leitor monta blocos.
  def processor(attachment)
    tipo = formato(attachment)
    source = Autonomia::Agents::Operate::MessageMedia::SourceLike.new(attachment.file, attachment.file.blob.filename.to_s, tipo)
    return Processors::Pdf.new(source, ocr: false) if tipo == 'pdf'

    Processors::Dispatcher::MAP.fetch(tipo).new(source)
  end
end
