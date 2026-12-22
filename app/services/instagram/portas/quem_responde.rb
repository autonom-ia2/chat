# Quem responde o Direct de uma caixa, para as telas das portas de entrada (#4012): o agente de IA da plataforma, que também
# escreve as perguntas com o que sabe; o robô de outro sistema, de quem só temos o nome; ou a equipe (nil). Só conta quem
# responde agora: com o agente parado, a tela diz que a equipe responde.
class Instagram::Portas::QuemResponde
  def initialize(inbox)
    @inbox = inbox
  end

  def nome
    agente&.name || robo&.name
  end

  # O Autonomia::Agents::Agent que atende primeiro.
  def agente
    return @agente if defined?(@agente)

    ligados = Autonomia::Agents::Config.enabled?(@inbox.account)
    primeiro = Autonomia::Agents::QuemResponde.porta_da_caixa(@inbox)&.agent if ligados
    @agente = (primeiro if primeiro&.atende_cliente?)
  end

  private

  def robo
    @robo ||= Autonomia::Agents::QuemAtendeACaixa.robos_de_outro_sistema(@inbox).includes(:agent_bot).first&.agent_bot
  end
end
