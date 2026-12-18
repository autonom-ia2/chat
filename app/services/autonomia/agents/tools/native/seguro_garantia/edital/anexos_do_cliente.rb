# OS ARQUIVOS QUE O CLIENTE MANDOU NESTA CONVERSA (#3967, #3991): os mesmos para quem lê o documento (`LerEditalGarantia`) e para
# quem monta o caso que vai à equipe (`CasoParaAEquipe`). Do mais novo ao mais antigo; a mensagem que ele apagou guarda o anexo, e
# fica de fora.
module Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::AnexosDoCliente
  Edital = Autonomia::Agents::Tools::Native::SeguroGarantia::Edital

  # Quantos anexos do cliente olhar, do mais novo ao mais antigo.
  JANELA = 32

  module_function

  def todos(conversa)
    do_cliente = conversa.messages.sem_importadas.chat.incoming
                         .where("((messages.content_attributes #>> '{}')::jsonb ->> 'deleted_by_contact_at') IS NULL")
    Attachment.where(account_id: conversa.account_id, message_id: do_cliente.select(:id)).includes(file_attachment: :blob)
              .order(message_id: :desc, id: :desc).limit(JANELA).select { |anexo| anexo.file.attached? }
  end

  def pdfs(conversa)
    todos(conversa).select { |anexo| pdf?(anexo) }
  end

  # Os que não são foto, áudio nem vídeo: o PDF e o que não abre aqui, como o Word e a planilha.
  def documentos(conversa)
    todos(conversa).select { |anexo| anexo.file_type.to_s == 'file' }
  end

  # Os que a leitura do documento abre: o PDF e o Word (.docx).
  def legiveis(conversa)
    todos(conversa).select { |anexo| legivel?(anexo) }
  end

  def pdf?(anexo)
    Edital::Arquivo.do_tipo?(anexo.file.blob)
  end

  def legivel?(anexo)
    pdf?(anexo) || Edital::ArquivoDoWord.do_tipo?(anexo.file.blob)
  end

  def nome(anexo)
    anexo.file.filename.to_s
  end
end
