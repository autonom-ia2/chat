# Processa o `call.status` do motor fora do webhook (#3502, Waha::Ligacoes::Status). O toque que chega antes da linha
# da ligação na conversa fica guardado (Waha::Ligacoes::ToquePendente), e a linha, quando o conector a grava, o dispara
# na hora (Waha::Ligacoes::LinhaListener, #3506). Sem linha dentro do tempo do toque, a ligação toca só no celular.
# Sem os argumentos no log: o evento traz o número de quem ligou.
class Waha::Ligacoes::StatusJob < ApplicationJob
  queue_as :high
  self.log_arguments = false

  # `_tentativa`: os jobs agendados pela versão anterior (até #3506) ainda trazem o número da tentativa.
  def perform(sessao, evento, _tentativa = nil)
    inbox = Waha::Ligacoes::Caixa.da_sessao(sessao)
    return if inbox.nil?
    return unless processar(inbox, evento) == :espera

    # Guarda antes de conferir de novo: a linha gravada entre a primeira busca e a guarda não acharia o toque, e é esta
    # segunda busca que a acha. Os dois dispararem juntos não toca duas vezes (Status confere o registro da ligação).
    Waha::Ligacoes::ToquePendente.guardar(inbox, sessao, evento)
    processar(inbox, evento)
  end

  private

  def processar(inbox, evento)
    Waha::Ligacoes::Status.new(inbox: inbox, evento: evento).perform
  end
end
