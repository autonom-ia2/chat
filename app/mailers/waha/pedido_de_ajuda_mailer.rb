# O aviso à nossa equipe quando um número de WhatsApp está numa caixa de outra conta ou em outro sistema (#3407 frente D).
# Vai para o endereço da instalação, em texto simples, com o que a equipe precisa para liberar o número e responder a quem pediu.
class Waha::PedidoDeAjudaMailer < ApplicationMailer
  # Quem chama precisa saber que o envio falhou, para a tela oferecer tentar de novo: aqui o erro de SMTP não é engolido.
  rescue_from(*ExceptionList::SMTP_EXCEPTIONS) { |erro| raise erro }

  # A conta vem em `with(account:)`, como nos outros e-mails da conta.
  def pedido(user:, caso:, numero:, inbox: nil)
    account = params[:account]
    linhas = [
      I18n.t('waha.pedido_de_ajuda.intro'),
      '',
      I18n.t("waha.pedido_de_ajuda.casos.#{caso}"),
      I18n.t('waha.pedido_de_ajuda.conta', id: account.id, nome: account.name),
      inbox ? I18n.t('waha.pedido_de_ajuda.caixa', id: inbox.id, nome: inbox.name) : I18n.t('waha.pedido_de_ajuda.sem_caixa'),
      I18n.t('waha.pedido_de_ajuda.numero', numero: "+#{numero}"),
      I18n.t('waha.pedido_de_ajuda.quem', nome: user.available_name, email: user.email)
    ]
    assunto = I18n.t('waha.pedido_de_ajuda.assunto', numero: "+#{numero}", conta: account.id)
    mail(to: ENV.fetch(Waha::Conexoes::PedidoDeAjuda::ENDERECO), reply_to: user.email, subject: assunto,
         delivery_method_options: Waha::Conexoes::PedidoDeAjuda::PRAZO_DO_SMTP) do |format|
      format.text { render plain: linhas.join("\n") }
    end
  end
end
