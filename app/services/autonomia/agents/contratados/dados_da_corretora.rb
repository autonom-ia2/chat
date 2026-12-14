# A CORRETORA TROCA OS SEUS DADOS NO AGENTE CONTRATADO (#3211): o nome do agente e o nome e a apresentação da
# corretora, com as mesmas conferências do `Contratar`. O modelo da marca não muda, e a base oficial não é semeada de
# novo (ela não depende desses dados). A instrução do turno seguinte já sai com os dados novos (`Contratados::Instrucao`).
# #3505: e o horário da equipe, o jeito de atender e as perguntas ligadas; sem eles (nil), o guardado fica como está.
# #3505: sem os três nomes (nil), a troca é só do resto, e os nomes ficam os guardados, relidos sob a trava: a tela das
# perguntas não manda os nomes que leu, para não desfazer uma troca de nome feita em outra aba. #3574: e os guardados
# não são conferidos de novo, para um nome antigo fora da regra de hoje não travar a troca do resto.
class Autonomia::Agents::Contratados::DadosDaCorretora
  Recusado = Autonomia::Agents::Contratados::Contratar::Recusado
  NOMES = Autonomia::Agents::Contratados::Contratar::CAMPOS.keys.freeze

  def initialize(agent:, nome_agente:, nome_corretora:, sobre_corretora:, # rubocop:disable Metrics/ParameterLists
                 horario_equipe: nil, comportamento: nil, perguntas: nil)
    @agent = agent
    @dados = { nome_agente: nome_agente, nome_corretora: nome_corretora, sobre_corretora: sobre_corretora,
               horario_equipe: horario_equipe, comportamento: comportamento, perguntas: perguntas }
  end

  def call
    raise Recusado, 'indisponivel' if @agent.deleted? || !@agent.contratado?

    marca = Autonomia::Agents::Contratados.marca(@agent)
    valores = Autonomia::Agents::Contratados::Contratar.conferir!(account: @agent.account, modelo: marca['modelo'],
                                                                  nomes: !sem_nomes?, **@dados)
    nome_antes = @agent.name
    # Relida sob a trava: a versão da base, gravada à parte (`Base.semear!`), não pode voltar à que foi lida antes.
    @agent.with_lock do
      raise Recusado, 'indisponivel' if @agent.deleted? || !@agent.contratado?

      nova = Autonomia::Agents::Contratados.marca(@agent).merge(valores)
      @agent.update!(name: nova['nome_agente'],
                     config: @agent.config.to_h.merge(Autonomia::Agents::Contratados::MARCA => nova))
    end
    # #3622: a voz acompanha o nome do agente (fora da trava: é uma chamada ao modelo).
    Autonomia::Agents::VozDoNome.depois_da_troca!(@agent, nome_antes)
    @agent
  end

  private

  def sem_nomes?
    NOMES.all? { |campo| @dados[campo.to_sym].nil? }
  end
end
