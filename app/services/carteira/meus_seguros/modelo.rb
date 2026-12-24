# O modelo da Meta que leva o link de "Meus seguros" fora das 24 horas (#4145), no molde de Carteira::Cotacao::Modelos. A
# requisição só lê a lista da caixa; quem pede o modelo à Meta é Carteira::MeusSeguros::ModeloJob, e só com o Aviso de serviço
# ligado pelo dono da conta. O primeiro toque fora das 24 horas põe o pedido na fila, no máximo um por caixa a cada CURA.
module Carteira::MeusSeguros::Modelo
  FINALIDADE = 'meus_seguros'.freeze
  TRAVA = 'carteira:meus_seguros:modelo:%<inbox_id>d'.freeze
  CURA = 15.minutes.to_i

  module_function

  # -> { nome:, idioma:, ... } do modelo aprovado nesta caixa, ou nil.
  def pronto(inbox)
    resultado = Whatsapp::Templates::Garantir.call(inbox: inbox, finalidade: FINALIDADE, criar: false)
    return resultado if resultado[:status] == :pronto

    pedir(inbox) if resultado[:motivo] == 'ausente'
    nil
  end

  # O texto do modelo com os valores no lugar: o que a conversa mostra.
  def escrito(corpo)
    corpo.reduce(Whatsapp::Templates::Finalidades.pronto(FINALIDADE).texto) { |texto, (numero, valor)| texto.gsub("{{#{numero}}}") { valor } }
  end

  # Um erro aqui não pode atrapalhar o envio, que segue pelo outro caminho.
  def pedir(inbox)
    return unless WhatsappTemplateConsent.ativo?(inbox.account, :utility)
    return unless Redis::Alfred.set(format(TRAVA, inbox_id: inbox.id), 1, nx: true, ex: CURA)

    Carteira::MeusSeguros::ModeloJob.perform_later(inbox.id)
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: inbox.account).capture_exception
  end
end
