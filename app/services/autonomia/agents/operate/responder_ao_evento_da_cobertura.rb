# O TURNO DO AGENTE QUANDO A APÓLICE ACABA DE SER LIDA (#4066). É o turno de evento (`ResponderAoEvento`: uma mensagem só, o silêncio
# como falha), com a nota do sistema no contexto do turno (`VoltaDoSeguro`) e o evento da cobertura, que não tem execução. Quem decide a nova
# tentativa e a equipe é o `CoberturaLidaJob`. Quando a agente já tinha a resposta numa ligação (#4147), o turno lê o que ela falou
# depois, e o sinal de silêncio quer dizer que a pessoa já ouviu. Sem a leitura, o que ela ouviu é que a equipe responde
# (`JA_AVISADA`): a conversa vai para a equipe na hora, sem outra tentativa, que repetiria o aviso.
#
# O PDF QUE O CLIENTE PEDIU (#4146) já vai marcado: sai antes da fala, sem depender de o modelo pedir de novo. Se ele não
# saiu, a fala também não sai, porque diria que foi: o job tenta de novo e, se não der, a equipe manda.
class Autonomia::Agents::Operate::ResponderAoEventoDaCobertura < Autonomia::Agents::Operate::ResponderAoEvento
  include ::Autonomia::Agents::Operate::VoltaDoSeguro

  ENTREGA_DO_PDF = ::Autonomia::Agents::Tools::Native::SegurosDoCliente::EntregaDaApolice
  JA_AVISADA = 'ja_avisada'.freeze

  def perform
    resultado = super
    return resultado unless resultado.error == 'sinal' && ditas_na_ligacao.any?
    return Result.new(status: :silenced, error: JA_AVISADA) unless @evento.lida

    @evento.ouvida!(@conversation)
    Result.new(status: :replied)
  end

  private

  def nota = @evento.nota_do_sistema(ditas_na_ligacao)

  # A apólice pode não dizer: aí o cliente ouve que a equipe responde.
  def desfechos_aceitos = [Desfecho::RESPONDEU, Desfecho::COM_A_EQUIPE]

  def ditas_na_ligacao
    @ditas_na_ligacao ||= @evento.falas_na_ligacao(@conversation)
  end

  # A pergunta veio antes da pausa ou do bloqueio: a resposta dela ainda sai.
  def iniciado_em = @evento.pedida_em

  # Conferido de novo na hora de postar: alguém pode ter respondido enquanto a IA escrevia.
  def still_eligible? = super && @evento.motivo_para_calar(@conversation).nil?

  # O agente diz que a equipe responde: ela é chamada mesmo que o modelo esqueça o sinal. É o que ele declara, ou o que sobra dizer sem a
  # leitura. A que terminou neste turno (`cobertura_em_maos?`) já deu a resposta a ele.
  def handoff_if_signaled(result)
    return super if result.handoff&.dig(:should) || !a_equipe_responde?

    super(::Autonomia::Agents::AnswerResult.new(reply: result.reply, confidence: result.confidence, handoff: { should: true, reason: nil }))
  end

  def a_equipe_responde?
    delivery.volta&.valor == Desfecho::COM_A_EQUIPE || !(@evento.lida || delivery.cobertura_em_maos?)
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
      !ENTREGA_DO_PDF.enviada_ha_pouco?(@conversation, @evento.apolice, de_novo: @evento.de_novo)
  end

  def chave_do_evento = ::Autonomia::Agents::Tools::EventoDaCobertura::CHAVE
end
