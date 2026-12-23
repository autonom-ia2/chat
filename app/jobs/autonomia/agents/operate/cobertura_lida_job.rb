# O AGENTE VOLTA COM A RESPOSTA DA COBERTURA (#4066). Quem enfileira é a consulta (`Native::SegurosDoCliente`), quando a apólice
# ainda não foi lida e o agente disse ao cliente que já responde. O job espera a leitura (Carteira::LerCoberturasJob) terminar e
# aciona um turno do agente. O cliente não fica esperando: sem leitura no prazo, o agente avisa e chama a equipe, e se nem isso ele
# consegue, a conversa vai para a equipe.
#
# Antes de falar: o turno do cliente em curso espera; a fala já postada não se repete; com um atendente na conversa, ou com o agente
# fora, ninguém fala por cima.
class Autonomia::Agents::Operate::CoberturaLidaJob < ApplicationJob
  queue_as :medium

  Operate = ::Autonomia::Agents::Operate
  # A leitura leva de segundos a três minutos (Carteira::Coberturas::Perguntar::TIMEOUT).
  ESPERA = 15.seconds
  PASSADAS = 20
  TENTATIVAS = 2

  # pedida_em: o instante do pedido de leitura (`coberturas_pedidas_em`), em segundos. passo: [passada, tentativa].
  def perform(conversa_id, agente_id, apolice_id, pedida_em, passo = [0, 0])
    @conversa = Conversation.find_by(id: conversa_id)
    return if @conversa.nil?

    passada, tentativa = passo
    @pedido = [conversa_id, agente_id, apolice_id, pedida_em]
    @apolice = Carteira::Apolice.find_by(id: apolice_id, account_id: @conversa.account_id)
    evento = Autonomia::Agents::Tools::EventoDaCobertura.new(apolice_id: apolice_id, apolice: @apolice, pedida_em: pedida_em, lida: lida?)
    return anotar('ja_publicado') if evento.publicado?(@conversa)
    return de_novo(passada + 1, tentativa) if passada < PASSADAS && (lendo? || turno_do_cliente_em_curso?)

    falar(evento, passada, tentativa)
  end

  private

  def lendo? = @apolice.present? && @apolice.pdf.attached? && @apolice.coberturas.nil?

  def lida? = @apolice.present? && Carteira::Coberturas.de(@apolice).to_h['linhas'].present?

  def turno_do_cliente_em_curso?
    Operate::TurnoEmCurso.em_curso?(@conversa.id) || Operate::FalaEmCurso.ocupada_por_outro?(@conversa.id, nil)
  end

  def falar(evento, passada, tentativa)
    vinculo = Operate.eligible_agent_inbox(@conversa.reload, iniciado_em: evento.pedida_em)
    return anotar('inelegivel') if vinculo.nil? || vinculo.autonomia_agent_id != @pedido.second

    resultado = Operate::ResponderAoEventoDaCobertura.new(conversation: @conversa, agent_inbox: vinculo, evento: evento).perform
    return anotar('falou') if resultado.status == :replied
    return anotar(resultado.error) if %w[nao_elegivel sinal].include?(resultado.error)
    return de_novo(passada, tentativa + 1) if tentativa + 1 < TENTATIVAS

    chamar_a_equipe(vinculo)
  end

  def de_novo(passada, tentativa)
    self.class.set(wait: ESPERA).perform_later(*@pedido, [passada, tentativa])
  end

  def chamar_a_equipe(vinculo)
    passou = false
    @conversa.with_lock do
      next unless Operate.espelho_no_comando?(@conversa, vinculo)

      @conversa.bot_handoff!
      passou = true
    end
    return anotar('ja_com_a_equipe') unless passou

    Operate::EventLogger.handed_off(agent: vinculo.agent, conversation: @conversa, result: nil, reason: 'ai_unavailable')
    anotar('com_a_equipe')
  end

  # Só ids e rótulos.
  def anotar(desfecho)
    Rails.logger.info("[autonomia][cobertura_lida] conversa=#{@conversa.id} apolice=#{@apolice&.id} #{desfecho}")
    nil
  end
end
