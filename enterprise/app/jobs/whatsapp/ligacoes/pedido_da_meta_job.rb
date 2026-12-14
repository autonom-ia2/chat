# #3761 — pede de novo à Meta para liberar as ligações da caixa, quando o pedido anterior falhou por algo passageiro
# (Whatsapp::Ligacoes::PedidoDaMeta). Só segue se o pedido guardado ainda é o que marcou esta tentativa: quem pediu de
# novo, desligou ou já está com as ligações liberadas no meio do caminho tira a vez dela (conferido de novo dentro da
# trava da caixa, em PedidoDaMeta#pedir).
class Whatsapp::Ligacoes::PedidoDaMetaJob < ApplicationJob
  queue_as :default

  def perform(channel_id, tentativa, retry_at)
    channel = Channel::Whatsapp.find_by(id: channel_id)
    return unless channel && channel.calling_request['retry_at'] == retry_at

    pedido = Whatsapp::Ligacoes::PedidoDaMeta.new(channel)
    # A caixa deixou de poder ter ligações (coexistência, ligações tiradas da conta): nada a pedir.
    return pedido.esquecer unless channel.voice_available?

    pedido.pedir(tentativa: tentativa, retry_at: retry_at)
  end
end
