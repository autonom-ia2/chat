# O modelo do WhatsApp oficial com que o aviso sai (#4010): um só para todos os casos, porque o que muda vai na variável e no botão. Quem o
# pede à Meta é o Venda::ModeloDoWhatsappJob; aqui só se lê o que a caixa já tem.
module Crm::AvisoNoWhatsapp::Modelo
  FINALIDADE = :aviso_do_direct

  module_function

  # -> { name:, lang_code: }, ou nil sem o modelo aprovado nesta caixa.
  def aprovado(inbox)
    modelo = Whatsapp::Templates::Garantir.call(inbox: inbox, finalidade: FINALIDADE, criar: false)
    { name: modelo[:nome], lang_code: modelo[:idioma] } if modelo[:status] == :pronto
  end

  # Como o provedor recebe. A frase vai no idioma do modelo. nil quando não há o que dizer (a conversa foi apagada).
  def preenchido(inbox, aviso)
    modelo = aprovado(inbox)
    frase = I18n.with_locale(modelo[:lang_code]) { aviso.frase } if modelo
    return if frase.blank?

    modelo.merge(parameters: [{ type: 'body', parameters: [{ type: 'text', text: frase }] },
                              { type: 'button', sub_type: 'url', index: '0', parameters: [{ type: 'text', text: aviso.caminho }] }])
  end
end
