# Os PDFs que já chegaram nas conversas de uma pessoa (E6.5, #2899), para "escolher um PDF da conversa" no seguro de outra
# corretora: do mais novo para trás, só das conversas que quem pede pode ler (Contacts::ConversasLegiveis, a regra do
# histórico do contato) e só o que foi trocado com a pessoa (nota interna da equipe não entra). O tipo é o que o
# armazenamento guardou do arquivo; quem lê confere o conteúdo de novo (Carteira::DeFora::Ler).
#
# Os que a pessoa mandou vêm antes dos da corretora (cotação, comparativo): a apólice de outra corretora costuma vir dela, e não
# pode ficar de fora do limite (#4066).
#
# O nome do arquivo vai para a tela (é o que a pessoa reconhece, como na ficha), nunca para log.
class Carteira::DeFora::Arquivos
  TETO = 20
  DELA_PRIMEIRO = Arel.sql("CASE messages.message_type WHEN #{Message.message_types[:incoming]} THEN 0 ELSE 1 END")

  def initialize(pessoa, user:)
    @pessoa = pessoa
    @user = user
  end

  def call
    pdfs.limit(TETO).map do |anexo|
      { id: anexo.id, nome: anexo.file.filename.to_s, quando: anexo.created_at.to_i, doCliente: anexo.message.incoming?,
        url: anexo.file_url }
    end
  end

  # O anexo pedido, só entre os PDFs que esta pessoa pode escolher; nil quando não é um deles.
  def anexo(id)
    pdfs.find_by(id: id)
  end

  private

  def pdfs
    conversas = Contacts::ConversasLegiveis.call(@pessoa.id, user: @user, account: @pessoa.account)
    Attachment.where(account_id: @pessoa.account_id, file_type: 'file',
                     message_id: Message.where(conversation_id: conversas, private: false).select(:id))
              .joins(:message, :file_blob).where(active_storage_blobs: { content_type: Carteira::Pdf::TIPO })
              .preload(:message, file_attachment: :blob).order(DELA_PRIMEIRO, created_at: :desc, id: :desc)
  end
end
