# #4265: a mensagem atrasada vai ao robô de fora um pouco depois, se a equipe não a respondeu (Waha::MensagemAtrasada), e
# as que o cliente escreveu em seguida vão atrás dela (Waha::FilaDoRoboDeFora), um job por vez em cada conversa.
class Waha::MensagemAtrasadaJob < MutexApplicationJob
  queue_as :high

  # Falhou (o banco voltando, por exemplo): a mensagem continua na fila e tenta de novo por uns 15 minutos. Depois disso
  # ela sai, para não prender as seguintes, e o erro sobe.
  retry_on StandardError, wait: :polynomially_longer, attempts: 6 do |job, error|
    Waha::FilaDoRoboDeFora.tirar(job.arguments.first)
    raise error
  end
  retry_on_lock_conflict wait: 2.seconds, attempts: 30
  discard_on ActiveJob::DeserializationError

  # Sem `na_fila`: agendado pela versão anterior, que não tinha fila.
  def perform(message, na_fila: false)
    robos = AgentBotListener.instance
    return robos.avisar_robos(message) unless na_fila

    with_lock(Waha::FilaDoRoboDeFora.trava(message), 30.seconds) do
      Waha::FilaDoRoboDeFora.soltar(message) { |da_vez| robos.avisar_robos(da_vez) }
    end
  end
end
