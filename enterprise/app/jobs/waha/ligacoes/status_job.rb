# Processa o `call.status` do motor fora do webhook (#3502, Waha::Ligacoes::Status). O toque que chega antes da linha
# da ligação na conversa espera um pouco e tenta de novo (ESPERAS); depois disso a ligação toca só no celular.
# Sem os argumentos no log: o evento traz o número de quem ligou.
class Waha::Ligacoes::StatusJob < ApplicationJob
  queue_as :high
  self.log_arguments = false

  ESPERAS = [1, 2, 3].freeze

  def perform(sessao, evento, tentativa = 0)
    inbox = Waha::Ligacoes::Caixa.da_sessao(sessao)
    return if inbox.nil?

    resultado = Waha::Ligacoes::Status.new(inbox: inbox, evento: evento).perform
    return unless resultado == :espera

    espera = ESPERAS[tentativa]
    self.class.set(wait: espera.seconds).perform_later(sessao, evento, tentativa + 1) if espera
  end
end
