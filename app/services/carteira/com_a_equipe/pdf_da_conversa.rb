# Um PDF que já chegou nas conversas do cliente (#4148; Carteira::DeFora::Arquivos), para o seguro da carteira que está sem o PDF. O
# seguro fica com uma cópia: apagar a mensagem não o deixa sem o arquivo.
#
# Recusas (CustomExceptions::CarteiraRecusa): `arquivo_obrigatorio` (não é um dos que esta pessoa pode ler) e `arquivo_grande`.
class Carteira::ComAEquipe::PdfDaConversa
  def initialize(conversa, user:)
    @conversa = conversa
    @user = user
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
