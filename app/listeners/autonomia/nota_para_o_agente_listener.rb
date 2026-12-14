# A nota interna da equipe, neutralizada para o agente (#3606): ao criar ou editar a nota, enfileira a neutralização.
# Só confere e enfileira; o modelo roda no job. Gravar a versão neutra não dispara evento, e uma atualização que não
# muda o texto não enfileira (o hash do conteúdo continua batendo).
class Autonomia::NotaParaOAgenteListener < BaseListener
  def message_created(event)
    Autonomia::Agents::NotaParaOAgente.enfileirar(event.data[:message])
  end

  def message_updated(event)
    Autonomia::Agents::NotaParaOAgente.enfileirar(event.data[:message])
  end
end
