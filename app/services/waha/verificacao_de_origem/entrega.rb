# Uma entrega de webhook na verificação de origem (#3325). Mensagem comum: só a leitura do payload em memória, sem banco,
# sem Redis e sem espera.
class Waha::VerificacaoDeOrigem::Entrega
  DA_CAIXA = 'api_inbox_webhook'.freeze

  def initialize(url, payload, webhook_type)
    @url = url
    @dados = payload.to_h.with_indifferent_access
    @da_caixa = webhook_type.to_s == DA_CAIXA
  end

  def liberada?
    return true unless operacao_ao_conector?
    return true if envio? && Waha::OperacaoInterna.usar_autorizacao(@dados[:id])

    recusar
    false
  end

  def operacao_ao_conector?
    Waha::OperacaoInterna.operacao?(@dados) && vai_ao_conector?
  end

  def motivo(account)
    nome = Waha::OperacaoInterna.conversa_tecnica?(@dados) ? 'conversa_tecnica' : 'texto_reservado'
    chave = "waha.verificacao_de_origem.#{nome}"
    I18n.t(chave, locale: account.locale, default: I18n.t(chave))
  end

  private

  # A caixa WAHA, ou qualquer webhook com o endereço de um motor nosso.
  def vai_ao_conector?
    (@da_caixa && canal.try(:waha_provider?)) || motor_nosso?
  end

  def canal
    Inbox.find_by(id: @dados.dig(:inbox, :id))&.channel
  end

  def motor_nosso?
    motores = [Waha::Config.api_url, Waha::Config.public_url, *Waha::EngineCapabilities.engines]
    motores.filter_map { |motor| host(motor) }.include?(host(@url))
  end

  def host(url)
    URI.parse(url.to_s).host&.downcase&.chomp('.')
  rescue URI::InvalidURIError
    nil
  end

  def envio?
    @da_caixa && @dados[:event] == Waha::OperacaoInterna::ENVIO
  end

  # Só os ids no log, nunca o texto. A autorizada que volta aqui (recibo, job repetido) já foi entregue: fica como está.
  def recusar
    Rails.logger.warn("[waha][verificacao_de_origem] recusada message=#{@dados[:id]} event=#{@dados[:event]}")
    return if !@da_caixa || Waha::OperacaoInterna.autorizada?(@dados[:id])

    message = Message.find_by(id: @dados[:id])
    return unless message && a_marcar?(message)

    Messages::StatusUpdateService.new(message, 'failed', motivo(message.account)).perform
  end

  # No envio, sempre. Na atualização, só a que está como enviada sem ter saído: a que já falhou fica com o motivo que tem,
  # sem novo evento; a entregue, a lida, a apagada e a editada (que saiu com o texto anterior) ficam como estão.
  def a_marcar?(message)
    return !message.failed? if envio?

    message.sent? && !message.deleted && message.content_attributes[Waha::RichNative::Edits::HISTORY_KEY].blank?
  end
end
