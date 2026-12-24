# O DOCUMENTO QUE O CLIENTE MANDOU E O TURNO NÃO LEU INTEIRO (#3967): o PDF ou o Word (#3991) escaneado, acima do limite do turno ou
# além dos primeiros da mensagem. Só para o contratado que tem a ferramenta que lê o documento inteiro: o aviso manda chamá-la, no
# lugar do aviso comum do turno (`Operate::MessageMedia::AVISOS`), que pede o arquivo de novo ao cliente. O arquivo que nem a
# ferramenta abre (o Word antigo, o compactado) fica com o aviso comum, que todo agente recebe. Os outros agentes continuam como eram.
module Autonomia::Agents::Contratados::PdfSemLeitura
  Arquivo = Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Arquivo
  ArquivoDoWord = Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::ArquivoDoWord

  FERRAMENTA = 'ler_edital_garantia'.freeze
  AVISO = "(O cliente mandou este documento, e ele não abriu inteiro aqui. Leia agora com #{FERRAMENTA}.)".freeze
  MAX = 5

  module_function

  # -> o resultado da mídia do turno com os documentos que faltaram, ou como veio.
  def completar(resultado, agent:, messages:)
    return resultado unless ::Autonomia::Agents::Contratados.modelo(agent).to_h[:ferramentas_nativas].to_a.include?(FERRAMENTA)

    avisos = faltam(resultado, messages).map { |blob| aviso(blob) }
    return resultado if avisos.empty?

    cobertos = avisos.pluck(:checksum)
    comuns = resultado.documents.reject { |doc| doc[:aviso] && cobertos.include?(doc[:checksum]) }
    ::Autonomia::Agents::Operate::MessageMedia::Result.new(images: resultado.images, transcripts: resultado.transcripts,
                                                           documents: comuns + avisos)
  end

  def aviso(blob)
    { name: blob.filename.to_s, text: AVISO, checksum: blob.checksum, aviso: true }
  end

  # Os documentos que a ferramenta lê e o turno não leu: o aviso comum do turno não conta como lido; o deste módulo, sim.
  def faltam(resultado, messages)
    lidos = resultado.documents.reject { |doc| doc[:aviso] && doc[:text] != AVISO }.pluck(:checksum)
    arquivos(messages).select { |blob| da_ferramenta?(blob) }.reject { |blob| lidos.include?(blob.checksum) }
                      .uniq(&:checksum).first(MAX)
  end

  # Foto, áudio e vídeo têm leitor próprio. A mensagem que o cliente apagou guarda o anexo, e a ferramenta não o lê.
  # Na ordem em que ele mandou (#4213): o banco não garante nenhuma, e o teto vale para os primeiros.
  def arquivos(messages)
    messages.reject { |message| message.content_attributes.to_h['deleted_by_contact_at'] }
            .flat_map { |message| message.attachments.sort_by(&:id) }.select { |anexo| anexo.file_type.to_s == 'file' }
            .filter_map { |anexo| anexo.file&.blob }
  end

  # O mesmo critério da ferramenta que lê.
  def da_ferramenta?(blob)
    Arquivo.do_tipo?(blob) || ArquivoDoWord.do_tipo?(blob)
  end
end
