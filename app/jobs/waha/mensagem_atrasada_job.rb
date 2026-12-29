# #4265: a mensagem atrasada vai ao robô de fora um pouco depois, se a equipe não a respondeu (Waha::MensagemAtrasada), e
# as que o cliente escreveu em seguida vão atrás dela (Waha::FilaDoRoboDeFora).
class Waha::MensagemAtrasadaJob < ApplicationJob
  queue_as :high

  discard_on ActiveJob::DeserializationError

  def perform(message)
    Waha::FilaDoRoboDeFora.soltar(message) { |da_vez| AgentBotListener.instance.avisar_robos(da_vez) }
  end
end
