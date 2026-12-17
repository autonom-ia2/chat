# #3980 — A Meta recusou o envio na hora (a resposta do POST /messages, não o aviso de status).
#
# 1. O código fica junto do erro, no formato que a própria Meta usa, "(#190) mensagem". O balão escolhe a frase pelo código
#    (`erroDaMeta.js`, #1655); sem ele, o atendente lia o texto cru em inglês. O 100 sozinho é "parâmetro inválido", então a
#    perda de acesso leva o subcódigo: "(#100/33) mensagem".
# 2. Recusa por perda de conexão (190, 100/33 e 133010, número sem registro na Meta) confere a saúde do número na hora, em
#    vez de esperar a checagem de 6 h. A recusa é o primeiro sinal, e a checagem, o segundo: se ela confirmar, a caixa fica
#    "precisa reconectar" e o Guia avisa; se ela ler o número conectado, a contagem zera (`HealthCheck`).
#
# Uma campanha recusa milhares de envios seguidos: só o primeiro de cada `INTERVALO` pede a checagem, e a recusa nunca soma
# mais de um sinal. Prepended em `WhatsappCloudService` e em `WhatsappCloudContactInfoRequestService` (o pedido de contato).
module Whatsapp::AccessLoss::SendRefusal
  NUMERO_SEM_REGISTRO = 133_010
  CONFERINDO = 'whatsapp:access_loss:conferindo:%<channel_id>s'.freeze
  INTERVALO = 5.minutes

  def handle_error(response, message)
    super
    conferir_conexao if conexao_perdida?(erro_da_meta(response))
  end

  def error_message(response)
    texto = super
    erro = erro_da_meta(response)
    return texto if texto.blank? || erro['code'].blank? || texto.start_with?('(#')

    "(##{codigo_do_erro(erro)}) #{texto}"
  end

  private

  def erro_da_meta(response)
    corpo = response.parsed_response
    erro = corpo['error'] if corpo.is_a?(Hash)
    erro.is_a?(Hash) ? erro : {}
  end

  def codigo_do_erro(erro)
    como_api_error(erro).access_lost? ? "#{erro['code']}/#{erro['error_subcode']}" : erro['code']
  end

  def conexao_perdida?(erro)
    erro['code'].to_i == NUMERO_SEM_REGISTRO || como_api_error(erro).authorization_error?
  end

  def como_api_error(erro)
    Whatsapp::HealthService::ApiError.new(message: erro['message'], http_status: nil, code: erro['code'], subcode: erro['error_subcode'])
  end

  # A mensagem já está marcada como falha. Um problema aqui (Redis, fila) vai para o log e não muda o resultado do envio; a
  # trava sai, para a próxima recusa pedir a checagem.
  def conferir_conexao
    return if whatsapp_channel.reauthorization_required?

    trava = format(CONFERINDO, channel_id: whatsapp_channel.id)
    return unless ::Redis::Alfred.set(trava, 1, nx: true, ex: INTERVALO.to_i)

    begin
      whatsapp_channel.authorization_error! if whatsapp_channel.authorization_error_count.zero?
      Channels::Whatsapp::HealthSyncJob.perform_later(whatsapp_channel)
    rescue StandardError
      ::Redis::Alfred.delete(trava)
      raise
    end
  rescue StandardError => e
    Rails.logger.error("[WHATSAPP ACCESS] conferência depois da recusa falhou channel_id=#{whatsapp_channel.id}: #{e.class}")
  end
end
