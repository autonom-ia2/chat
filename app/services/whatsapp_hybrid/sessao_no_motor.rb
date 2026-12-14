# A sessão do WhatsApp API como o motor a vê (#3407).
# `ler!`: {} só quando o motor diz que ela não existe (404). Sem resposta, levanta Waha::Client::Error: quem pede uma mudança
# (conectar, reconectar, pausar, retomar) não pode criar por cima de uma sessão que só não respondeu, nem gravar "desconectado".
# `ler`: {} também sem resposta. O envio lê assim de propósito: a caixa vira desconectada e a mensagem sai pela oficial.
module WhatsappHybrid::SessaoNoMotor
  module_function

  def ler!(client, nome)
    client.get_session(nome) || {}
  rescue Waha::Client::NotFound
    {}
  end

  def ler(client, nome)
    ler!(client, nome)
  rescue Waha::Client::Error
    {}
  end
end
