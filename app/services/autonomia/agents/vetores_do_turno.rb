# Os vetores já pagos no turno (#4082, V2). O Guia procura na base duas vezes com a mesma mensagem, uma para achar o fluxo de
# diagnóstico e outra para responder: a segunda reusa o vetor da primeira, sem outra ida ao provedor.
#
# Vive só durante um turno. A falha não fica guardada: a busca seguinte tenta de novo.
class Autonomia::Agents::VetoresDoTurno
  # O `EmbeddingService` da busca, com esta memória na frente.
  Servico = Struct.new(:vetores, :servico, :modelo) do
    def embed(texto)
      vetores.buscar([modelo, texto]) { servico.embed(texto) }
    end
  end

  def initialize
    @vetores = {}
  end

  def lembrando(servico, modelo) = Servico.new(self, servico, modelo)

  def buscar(chave)
    @vetores[chave] ||= yield.presence
    @vetores[chave] || []
  end
end
