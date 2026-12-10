# Fork (#3617): as gravações do WhatsApp oficial ficam no anexo da mensagem (ver Concerns::GravacaoDaLigacaoNaMensagem), então o
# job do upstream que as move para a ligação não mexe em nada. Sai junto com a trava do upload (#3629).
module Migration::GravacaoFicaNaMensagem
  def perform
    Rails.logger.info('[gravacao-fica-na-mensagem] gravações do WhatsApp oficial seguem no anexo da mensagem (#3617)')
  end
end
