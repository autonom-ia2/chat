# #4265: a mensagem atrasada vai ao robô de fora um pouco depois, se a equipe não a respondeu (Waha::MensagemAtrasada).
class Waha::MensagemAtrasadaJob < ApplicationJob
  queue_as :high

  discard_on ActiveJob::DeserializationError

  def perform(message)
    AgentBotListener.instance.avisar_robos(message)
  end
end
