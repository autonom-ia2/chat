# O TURNO DO AGENTE QUANDO A APÓLICE ACABA DE SER LIDA (#4066). É o turno de evento (`ResponderAoEvento`: a nota do sistema no lugar
# da pergunta, uma mensagem só, o silêncio como falha), com o evento da cobertura, que não tem execução. Quem decide a nova
# tentativa e a equipe é o `CoberturaLidaJob`.
#
# O PDF QUE O CLIENTE PEDIU (#4146) já vai marcado: sai antes da fala, sem depender de o modelo pedir de novo. Se ele não
# saiu, a fala também não sai, porque diria que foi: o job tenta de novo e, se não der, a equipe manda.
class Autonomia::Agents::Operate::ResponderAoEventoDaCobertura < Autonomia::Agents::Operate::ResponderAoEvento
  ENTREGA_DO_PDF = ::Autonomia::Agents::Tools::Native::SegurosDoCliente::EntregaDaApolice

  private

  # A pergunta veio antes da pausa ou do bloqueio: a resposta dela ainda sai.
  def iniciado_em = @evento.pedida_em

  # Conferido de novo na hora de postar: alguém pode ter respondido enquanto a IA escrevia.
  def still_eligible? = super && @evento.motivo_para_calar(@conversation).nil?

  # Sem a leitura, o agente diz que a equipe responde: ela é chamada mesmo que o modelo esqueça o sinal. A leitura que terminou
  # neste turno (`cobertura_em_maos?`) já deu a resposta a ele.
  def handoff_if_signaled(result)
    return super if @evento.lida || delivery.cobertura_em_maos? || result.handoff&.dig(:should)

    super(::Autonomia::Agents::AnswerResult.new(reply: result.reply, confidence: result.confidence, handoff: { should: true, reason: nil }))
  end

  def delivery
    @delivery ||= ::Autonomia::Agents::Tools::Delivery.new(conversation: @conversation, agent_inbox: @agent_inbox,
                                                           evento: @evento.tipo, marca_do_evento: @evento.marca).tap { |entrega| com_o_pdf(entrega) }
  end

  def com_o_pdf(entrega)
    return unless @evento.lida && @evento.assunto == ::Carteira::Coberturas::PDF

    entrega.marcar_cartao(ENTREGA_DO_PDF.cartao(@evento.apolice, de_novo: @evento.de_novo))
  end

  def pdf_antes_no_canal
    super || (silencio('pdf_nao_saiu') if faltou_o_pdf?)
  end

  def faltou_o_pdf?
    cartoes_antes.any? { |cartao| ::Autonomia::Agents::Operate::CartoesAntesDaFala.faltou?(@conversation, cartao['token']) } &&
      (@evento.de_novo || !ENTREGA_DO_PDF.enviada_ha_pouco?(@conversation, @evento.apolice))
  end

  def chave_do_evento = ::Autonomia::Agents::Tools::EventoDaCobertura::CHAVE
end
