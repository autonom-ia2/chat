# O AGENTE VOLTA COM A RESPOSTA DA COBERTURA OU DA PARCELA, OU COM O PDF (#4066, #4146). Quem enfileira é a consulta
# (`Native::SegurosDoCliente`), quando o cliente perguntou de um deles, a apólice ainda não foi lida e o agente disse que já responde. O job
# espera a leitura (Carteira::LerCoberturasJob) terminar e aciona um turno do agente. O cliente não fica esperando: sem leitura no prazo, o agente
# avisa e chama a equipe, e se nem isso ele consegue, a conversa vai para a equipe. Quando quem está com a conversa é uma pessoa, ou um
# agente que não consulta os seguros, ela fica onde está, com uma nota privada dizendo o que o cliente ainda espera.
#
# Antes de falar: a ligação e o turno do cliente em curso esperam, e ninguém fala por cima de quem já respondeu
# (`EventoDaCobertura#motivo_para_calar`).
class Autonomia::Agents::Operate::CoberturaLidaJob < ApplicationJob
  queue_as :medium

  Operate = ::Autonomia::Agents::Operate
  # 7 minutos: a leitura leva de segundos a três minutos (Carteira::Coberturas::Perguntar::TIMEOUT), e cabem as duas tentativas dela.
  # Quando ela desiste antes, a espera acaba na hora.
  ESPERA = 15.seconds
  PASSADAS = 28
  # Quem espera o turno do cliente espera além do prazo da leitura.
  PASSADAS_DO_TURNO = 40
  # 15 minutos: a ligação que dura mais que isso não segura a resposta para sempre.
  PASSADAS_NA_LIGACAO = 60
  # 1 minuto: quem desligou no meio da resposta, até a ponte gravar o que ele não ouviu (#4147).
  PASSADAS_DA_PONTE = 4
  TENTATIVAS = 2
  # Ela já ouviu que a equipe responde, ou o agente já tentou outra vez no próprio turno (#4148).
  SEM_OUTRA_TENTATIVA = [Operate::ResponderAoEventoDaCobertura::JA_AVISADA, Operate::DesfechoDaVolta::NEM_DE_NOVO].freeze
  COMECO = { 'passada' => 0, 'tentativa' => 0, 'ligacao' => 0, 'ponte' => 0 }.freeze

  # pedido: 'agente', 'apolice', 'pedida_em' (o instante do pedido de leitura, em segundos), 'mensagem' (a pergunta do cliente) e
  # 'assunto' (Carteira::Coberturas::ASSUNTOS; sem ele, a cobertura). 'de_novo': o PDF que ele diz que não chegou (EntregaDaApolice.cartao).
  # 'falou_em': o instante da pergunta feita na ligação.
  def perform(conversa_id, pedido, passo = COMECO)
    @conversa = Conversation.find_by(id: conversa_id)
    return if @conversa.nil?

    @pedido = pedido
    @passo = COMECO.merge(passo)
    @apolice = Carteira::Apolice.find_by(id: pedido['apolice'], account_id: @conversa.account_id)
    @evento = evento
    motivo = @evento.motivo_para_calar(@conversa)
    return anotar(motivo) if motivo

    espera = o_que_esperar
    espera ? de_novo(espera) : falar
  end

  private

  def evento
    Autonomia::Agents::Tools::EventoDaCobertura.new(apolice_id: @pedido['apolice'], apolice: @apolice, pedida_em: @pedido['pedida_em'],
                                                    lida: lida?, assunto: assunto, mensagem_id: @pedido['mensagem'],
                                                    de_novo: @pedido['de_novo'], falou_em: @pedido['falou_em'])
  end

  def assunto = @pedido['assunto'] || Carteira::Coberturas::COBERTURA

  # A apólice responde. O PDF, só se ele ainda pode sair para quem está nesta conversa: senão, o agente diria que ele foi.
  def lida?
    return false unless @apolice.present? && Carteira::Coberturas.serve?(@apolice, assunto)

    assunto != Carteira::Coberturas::PDF || Autonomia::Agents::Tools::Native::SegurosDoCliente::EntregaDaApolice.pode_sair?(@apolice, @conversa)
  end

  def lendo?
    @apolice.present? && @apolice.pdf.attached? && !Carteira::Coberturas.pronta?(@apolice, assunto) && !Carteira::Coberturas.desistiu?(@apolice)
  end

  # -> o contador que anda, ou nil quando dá para falar.
  def o_que_esperar = pela_ligacao || pela_leitura

  def pela_leitura
    return 'passada' if @passo['passada'] < PASSADAS && lendo?

    'passada' if @passo['passada'] < PASSADAS_DO_TURNO && turno_do_cliente_em_curso?
  end

  def pela_ligacao
    return 'ligacao' if @passo['ligacao'] < PASSADAS_NA_LIGACAO && Autonomia::Agents::Voz::NaLigacao.segura?(@conversa)

    'ponte' if @passo['ponte'] < PASSADAS_DA_PONTE && @evento.ligacao_por_fechar?(@conversa)
  end

  def turno_do_cliente_em_curso?
    Operate::TurnoEmCurso.em_curso?(@conversa.id) || Operate::FalaEmCurso.ocupada_por_outro?(@conversa.id, nil)
  end

  def falar
    para_a_equipe_resolver unless @evento.lida
    vinculo = Operate.eligible_agent_inbox(@conversa.reload, iniciado_em: @evento.pedida_em)
    return deixar_nota if vinculo.nil?
    return sem_a_ferramenta(vinculo) unless consulta_os_seguros?(vinculo)

    resultado = Operate::ResponderAoEventoDaCobertura.new(conversation: @conversa, agent_inbox: vinculo, evento: @evento).perform
    resultado.status == :replied ? anotar('falou') : nao_falou(vinculo, resultado.error)
  end

  # Quem receber a conversa lê por que o agente não conseguiu, com o botão que resolve (#4148).
  def para_a_equipe_resolver
    agente = Autonomia::Agents::Agent.find_by(id: @pedido['agente'], account_id: @conversa.account_id)
    Carteira::ComAEquipe::Motivo.da_leitura(@conversa, agente, @apolice, assunto: assunto, mensagem: @pedido['mensagem']) if agente
  end

  def nao_falou(vinculo, motivo)
    return deixar_nota if motivo == 'nao_elegivel' && !mudou_de_agente?(vinculo)
    return chamar_a_equipe(vinculo) if SEM_OUTRA_TENTATIVA.include?(motivo)
    # O silêncio aqui também é falha: o agente prometeu a resposta.
    return de_novo('tentativa') if @passo['tentativa'] + 1 < TENTATIVAS

    chamar_a_equipe(vinculo)
  end

  # A conversa pode ter passado para outro agente durante a leitura. Quem está com ela responde, se também consulta os seguros.
  def consulta_os_seguros?(vinculo)
    Array(vinculo.agent.ferramentas_nativas).include?(Autonomia::Agents::Tools::Native::SegurosDoCliente::SLUG)
  end

  # O outro agente (o da cotação, por exemplo) está no meio do atendimento dele: a conversa não sai da mão dele.
  def sem_a_ferramenta(vinculo)
    vinculo.autonomia_agent_id == @pedido['agente'] ? chamar_a_equipe(vinculo) : deixar_nota
  end

  # Enquanto a IA escrevia: a nova tentativa fala por quem ficou com a conversa.
  def mudou_de_agente?(vinculo)
    atual = Operate.eligible_agent_inbox(@conversa.reload, iniciado_em: @evento.pedida_em)
    atual.present? && atual.id != vinculo.id
  end

  def de_novo(contador)
    self.class.set(wait: ESPERA).perform_later(@conversa.id, @pedido, @passo.merge(contador => @passo[contador] + 1))
  end

  def chamar_a_equipe(vinculo)
    passou = false
    @conversa.with_lock do
      next unless Operate.espelho_no_comando?(@conversa, vinculo) && @evento.motivo_para_calar(@conversa).nil?

      @conversa.bot_handoff!
      passou = true
    end
    return deixar_nota unless passou

    Operate::EventLogger.handed_off(agent: vinculo.agent, conversation: @conversa, result: nil, reason: 'ai_unavailable')
    # Quem recebe lê o que o cliente ainda espera. Sem a leitura, quem diz é a faixa (`para_a_equipe_resolver`).
    postar_a_nota if @evento.lida
    anotar('com_a_equipe')
  end

  # Para quem está com a conversa. Leva a marca do evento: a volta tem um desfecho só.
  def deixar_nota
    motivo = @conversa.with_lock do
      @evento.motivo_para_calar(@conversa) || (postar_a_nota && 'nota')
    end
    anotar(motivo)
  end

  def postar_a_nota
    Messages::MessageBuilder.new(
      nil, @conversa,
      ActionController::Parameters.new(
        content: I18n.with_locale(@conversa.account.locale) { I18n.t("carteira.agente.#{assunto}_sem_resposta") },
        message_type: 'outgoing', private: true, sender_type: 'AgentBot',
        sender_id: Autonomia::Agents::QuemResponde.agent_inbox(@conversa)&.agent_bot_id,
        content_attributes: { 'autonomia_agent_id' => @pedido['agente'], Autonomia::Agents::Tools::EventoDaCobertura::CHAVE => @evento.marca }
      )
    ).perform
  end

  # Só ids e rótulos.
  def anotar(desfecho)
    Rails.logger.info("[autonomia][cobertura_lida] conversa=#{@conversa.id} apolice=#{@apolice&.id} #{desfecho}")
    nil
  end
end
