# Desfaz o login da sessão e a deixa esperando um QR Code novo. Os mesmos passos para quem gerencia, para o convidado e
# para o membro da caixa.
module Waha::Conexoes::NovoQr
  module_function

  def gerar!(client, sessao)
    begin
      client.logout_session(sessao)
    rescue Waha::Client::Error
      client.restart_session(sessao)
    end
    # Em STOPPED o logout só limpa a autenticação e não religa a sessão; sem o
    # start, nenhum QR novo aparece e o botão "Gerar novo QR Code" não faz nada.
    client.start_session(sessao) if parada?(client, sessao)
  end

  def parada?(client, sessao)
    client.get_session(sessao).to_h['status'] == 'STOPPED'
  rescue Waha::Client::Error
    false
  end
end
