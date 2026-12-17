# O PDF QUE O CLIENTE MANDOU E O TURNO NÃO LEU (#3967): escaneado, acima do limite do turno ou além dos primeiros da mensagem; e o
# arquivo que ninguém abre aqui, como o contrato em Word (#3984), que o agente pede em PDF. Sem isto, o arquivo sem legenda não aparece
# para o agente de texto, que segue como se nada tivesse chegado. Só para o contratado que tem a ferramenta que lê o documento inteiro;
# os outros continuam como eram.
module Autonomia::Agents::Contratados::PdfSemLeitura
  FERRAMENTA = 'ler_edital_garantia'.freeze
  AVISO = "(O cliente mandou este PDF, e ele não abriu aqui. Leia agora com #{FERRAMENTA}.)".freeze
  AVISO_DE_OUTRO = '(O cliente mandou este arquivo, e só PDF e foto abrem aqui. Peça o mesmo documento em PDF.)'.freeze
  MAX = 5

  module_function

  # -> o resultado da mídia do turno com os arquivos que faltaram, ou como veio.
  def completar(resultado, agent:, messages:)
    return resultado unless ::Autonomia::Agents::Contratados.modelo(agent).to_h[:ferramentas_nativas].to_a.include?(FERRAMENTA)

    avisos = faltam(resultado, messages).map { |blob| aviso(blob) }
    return resultado if avisos.empty?

    ::Autonomia::Agents::Operate::MessageMedia::Result.new(images: resultado.images, transcripts: resultado.transcripts,
                                                           documents: resultado.documents + avisos)
  end

  def aviso(blob)
    { name: blob.filename.to_s, text: pdf?(blob) ? AVISO : AVISO_DE_OUTRO, checksum: blob.checksum }
  end

  # Os PDFs primeiro: cinco planilhas não podem esconder o contrato.
  def faltam(resultado, messages)
    lidos = resultado.documents.pluck(:checksum)
    faltando = arquivos(messages).reject { |blob| lidos.include?(blob.checksum) }.uniq(&:checksum)
    faltando.partition { |blob| pdf?(blob) }.flatten(1).first(MAX)
  end

  # Foto, áudio e vídeo têm leitor próprio. A mensagem que o cliente apagou guarda o anexo, e a ferramenta não o lê.
  def arquivos(messages)
    messages.reject { |message| message.content_attributes.to_h['deleted_by_contact_at'] }
            .flat_map { |message| message.attachments.to_a }.select { |anexo| anexo.file_type.to_s == 'file' }
            .filter_map { |anexo| anexo.file&.blob }
  end

  # O mesmo critério da ferramenta que lê.
  def pdf?(blob)
    blob.content_type.to_s.downcase.start_with?(Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Arquivo::TIPO) ||
      blob.filename.to_s.downcase.end_with?('.pdf')
  end
end
