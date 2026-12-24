# Um PDF que já chegou nas conversas do cliente (#4148; Carteira::DeFora::Arquivos), para o seguro da carteira que está sem o PDF certo. O
# seguro fica com uma cópia: apagar a mensagem não o deixa sem o arquivo.
#
# Recusas (CustomExceptions::CarteiraRecusa): `arquivo_obrigatorio` (não é um dos que esta pessoa pode ler) e `arquivo_grande`.
class Carteira::ComAEquipe::PdfDaConversa
  def initialize(conversa, user:)
    @conversa = conversa
    @user = user
  end

  # Os que a tela oferece. O que já está no seguro e não serve não é oferecido de novo.
  def para_escolher
    arquivos = Carteira::DeFora::Arquivos.new(@conversa.contact, user: @user).call
    guardado = Carteira::ComAEquipe::Estado.new(@conversa).apolice&.pdf&.blob
    return arquivos if guardado.nil?

    iguais = Attachment.where(id: arquivos.pluck(:id)).joins(:file_blob).where(active_storage_blobs: { checksum: guardado.checksum }).ids
    arquivos.reject { |arquivo| iguais.include?(arquivo[:id]) }
  end

  # -> o anexo.
  def achar!(id)
    anexo = Carteira::DeFora::Arquivos.new(@conversa.contact, user: @user).anexo(id) || recusar('arquivo_obrigatorio')
    recusar('arquivo_grande') if anexo.file.blob.byte_size > Carteira::Pdf.limite
    anexo
  end

  # O arquivo como Carteira::Pdf#guardar o recebe, aberto só dentro do bloco.
  def abrir(id)
    achar!(id).file.blob.open do |arquivo|
      yield ActionDispatch::Http::UploadedFile.new(tempfile: arquivo, filename: 'apolice.pdf', type: Carteira::Pdf::TIPO)
    end
  end

  private

  def recusar(codigo)
    raise CustomExceptions::CarteiraRecusa, codigo
  end
end
