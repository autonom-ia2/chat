# O TURNO DO AGENTE QUANDO A APÓLICE ACABA DE SER LIDA (#4066). É o turno de evento (`ResponderAoEvento`: a nota do sistema no lugar
# da pergunta, uma mensagem só, o silêncio como falha), com o evento da cobertura, que não tem execução. Quem decide a nova
# tentativa e a equipe é o `CoberturaLidaJob`.
class Autonomia::Agents::Operate::ResponderAoEventoDaCobertura < Autonomia::Agents::Operate::ResponderAoEvento
  private

  # A pergunta veio antes da pausa ou do bloqueio: a resposta dela ainda sai.
  def iniciado_em = @evento.pedida_em

  def delivery
    @delivery ||= ::Autonomia::Agents::Tools::Delivery.new(conversation: @conversation, agent_inbox: @agent_inbox,
                                                           evento: @evento.tipo, marca_do_evento: @evento.marca)
  end

  def chave_do_evento = ::Autonomia::Agents::Tools::EventoDaCobertura::CHAVE
end
