# #4265: a mensagem atrasada vai ao robô de fora um pouco depois, se a equipe não a respondeu (Waha::MensagemAtrasada), e
# as que o cliente escreveu em seguida vão atrás dela (Waha::FilaDoRoboDeFora), um job por vez em cada conversa.
class Waha::MensagemAtrasadaJob < MutexApplicationJob
  queue_as :high

  # Falhou (o banco voltando, por exemplo): a mensagem continua na fila e tenta de novo por uns 15 minutos. Depois disso
  # sai a que falhou, que pode não ser a deste job, para não prender as seguintes, e o erro sobe.
  retry_on StandardError, wait: :polynomially_longer, attempts: 6 do |job, error|
    job.desistir
    raise error
  end
  retry_on_lock_conflict wait: 2.seconds, attempts: 30
  discard_on ActiveJob::DeserializationError

  def perform(message)
    with_lock(Waha::FilaDoRoboDeFora.trava(message), 30.seconds) do
      Waha::FilaDoRoboDeFora.soltar(message) do |da_vez|
        @da_vez = da_vez
        AgentBotListener.instance.avisar_robos(da_vez)
      end
    end
  end

  def desistir
    Waha::FilaDoRoboDeFora.desistir(@da_vez) if @da_vez
  end
end
