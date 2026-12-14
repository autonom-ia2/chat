# Quem voltou do login único dos Anúncios (#2406) para o login do Instagram só tinha a Página inscrita: o Direct passa a
# chegar pela inscrição do próprio Instagram (#3492). A inscrição é uma chamada à Meta, então roda fora da trava da conta
# (Instagram::CallbacksController#reauthorize_inbox). O login já valeu; se a inscrição falha, o erro vai para o
# rastreador, em vez de sumir no rescue de Channel::Instagram#subscribe.
class Instagram::InscricaoDepoisDoLogin
  def initialize(channel, account)
    @channel = channel
    @account = account
  end

  def perform
    @channel.subscribe!
  rescue StandardError => e
    # Só a classe: a mensagem de um erro de rede pode trazer o endereço com o token.
    safe_error = Instagram::ConnectionError.new("subscription after reconnect failed: #{e.class.name}")
    Rails.logger.error("Instagram #{safe_error.message} (channel #{@channel.id})")
    ChatwootExceptionTracker.new(safe_error, account: @account).capture_exception
  end
end
