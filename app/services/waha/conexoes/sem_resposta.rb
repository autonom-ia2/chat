# O estado da sessão lido por uma tela, quando o motor do WhatsApp não responde (#3388). Cada consulta prende uma linha do servidor web
# até o limite. Por isso, "não deu para ver" vale por alguns segundos para todas as telas da mesma sessão, sem perguntar de novo.
#
# Só a falta de resposta é guardada: o erro que o motor respondeu, como sessão que não existe, não segura ninguém. Cada sessão tem a
# sua: uma que trava não esconde as outras. O toque no botão de reconectar esquece e pergunta de novo.
module Waha::Conexoes::SemResposta
  VALE_POR = 10.seconds

  # O estado da sessão, com o limite de tela. Levanta Waha::Client::Error, como o cliente.
  def self.ler(client, sessao)
    consultar(sessao) { client.get_session(sessao, **Waha::Client::LIMITE_DA_SESSAO).to_h }
  end

  def self.consultar(sessao, &)
    raise Waha::Client::Timeout, 'motor sem resposta há poucos segundos' if Rails.cache.read(chave(sessao))

    perguntar(sessao, &)
  end

  def self.esquecer(sessao)
    Rails.cache.delete(chave(sessao))
  end

  def self.perguntar(sessao)
    yield
  rescue Waha::Client::Error => e
    Rails.cache.write(chave(sessao), true, expires_in: VALE_POR) if e.status.nil?
    raise
  end

  def self.chave(sessao)
    "waha/sem_resposta/#{sessao}"
  end
  private_class_method :perguntar, :chave
end
