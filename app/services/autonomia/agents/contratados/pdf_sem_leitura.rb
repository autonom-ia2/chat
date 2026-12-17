# O PDF QUE O CLIENTE MANDOU E O TURNO NÃO LEU (#3967): escaneado, acima do limite do turno ou além dos primeiros da mensagem. Sem isto,
# o arquivo sem legenda não aparece para o agente de texto, que segue como se nada tivesse chegado. Só para o contratado que tem a
# ferramenta que lê o documento inteiro; os outros continuam como eram.
module Autonomia::Agents::Contratados::PdfSemLeitura
  FERRAMENTA = 'ler_edital_garantia'.freeze
  AVISO = "(O cliente mandou este PDF, e ele não abriu aqui. Leia agora com #{FERRAMENTA}.)".freeze
  MAX = 5

  module_function

  # -> o resultado da mídia do turno com os PDFs que faltaram, ou como veio.
  def completar(resultado, agent:, messages:)
    return resultado unless ::Autonomia::Agents::Contratados.modelo(agent).to_h[:ferramentas_nativas].to_a.include?(FERRAMENTA)

    avisos = faltam(resultado, messages).map { |blob| { name: blob.filename.to_s, text: AVISO, checksum: blob.checksum } }
    return resultado if avisos.empty?

    ::Autonomia::Agents::Operate::MessageMedia::Result.new(images: resultado.images, transcripts: resultado.transcripts,
                                                           documents: resultado.documents + avisos)
  end

  def faltam(resultado, messages)
    lidos = resultado.documents.pluck(:checksum)
    arquivos(messages).select { |blob| pdf?(blob) && lidos.exclude?(blob.checksum) }.uniq(&:checksum).first(MAX)
  end

  # A mensagem que o cliente apagou guarda o anexo, e a ferramenta não o lê.
  def arquivos(messages)
    messages.reject { |message| message.content_attributes.to_h['deleted_by_contact_at'] }
            .flat_map { |message| message.attachments.to_a }.filter_map { |anexo| anexo.file&.blob }
  end

  def pdf?(blob)
    blob.content_type.to_s.downcase.start_with?(Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Arquivo::TIPO)
  end
end
