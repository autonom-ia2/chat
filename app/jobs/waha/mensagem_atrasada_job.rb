# #4265: a mensagem atrasada vai ao robô de fora um pouco depois, se a equipe não a respondeu (Waha::MensagemAtrasada), e
# as que o cliente escreveu em seguida vão atrás dela (Waha::FilaDoRoboDeFora), um job por vez em cada conversa.
class Waha::MensagemAtrasadaJob < MutexApplicationJob
  queue_as :high

  # Falhou (o banco voltando, por exemplo): a mensagem continua na fila e tenta de novo por uns 15 minutos. Depois disso
  # ela sai, para não prender as seguintes. Se a que falhou foi outra, ela fica e ganha um job novo. O erro vai para o
  # rastreador e não sobe: o Sidekiq repetiria o job já esgotado.
  retry_on StandardError, wait: :polynomially_longer, attempts: 6 do |job, error|
    ChatwootExceptionTracker.new(error).capture_exception
    job.desistir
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
    message = arguments.first
    Waha::FilaDoRoboDeFora.desistir(message, tirar_da_fila: @da_vez == message)
  end
end
