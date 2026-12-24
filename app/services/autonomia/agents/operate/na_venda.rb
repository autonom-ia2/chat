# O LADO DO RESPONDER NA VENDA DO INSTAGRAM (#4010, Crm::MetaAds::ComentariosIa::Venda). Incluído no `Operate::Responder`.
#
# - Antes da IA: o que a empresa vende entra no contexto do turno (`contexto_da_venda`), e a resposta sai do motor que confere preço e
#   link (`Venda::Resposta`). Sem venda na conversa, o motor e o pedido ao modelo são os de sempre.
# - Depois da IA e antes da entrega: o que a pessoa disse é guardado (`Venda::Registrar`), porque vale mesmo que a fala não saia, e a
#   dona é avisada. A compra que chega à dona por esse aviso não passa a conversa também: ela é chamada uma vez, e a atendente segue
#   com a pessoa. Sem ninguém para receber o aviso, a passagem que o modelo pediu vale como sempre.
# - Depois da fala inteira: a oferta conta como feita, e a atendente que parou de vender passa a conversa (`Venda::DepoisDaFala`). Em
#   pedaços, quem faz isso é o ChunkedDeliveryJob, pela `marca_da_venda`: só um id e um sinal, porque os argumentos do job vão ao log.
#
# Falha ao ler ou guardar a venda não cala o agente: vai ao rastreador, e o turno segue.
module Autonomia::Agents::Operate::NaVenda
  VENDA = Crm::MetaAds::ComentariosIa::Venda

  private

  # O Venda::Contexto do turno, ou nil. Com a chave da conta desligada, sai sem ir ao banco.
  def venda
    return @venda if defined?(@venda)

    @venda = VENDA::Contexto.do_turno(@conversation, agent: @agent, proxima: quem_fala.proxima?).tap { |contexto| contexto&.texto }
  rescue StandardError => e
    falhou_na_venda(e)
    @venda = nil
  end

  def contexto_da_venda = venda&.texto

  # A atendente que a venda criou, sem nada à venda: acolhe, e o servidor passa a conversa.
  def sem_nada_a_dizer? = venda.present? && venda.parou?

  # O turno da passagem não devolve a conversa que acabou de receber.
  def passa_sem_nada_a_dizer? = sem_nada_a_dizer?

  # A conta tirou a chave dela: a venda nunca usa a da plataforma. Sem resposta, a conversa vai para a equipe (`passar_sem_resposta`).
  def venda_sem_chave?
    venda.present? && Crm::MetaAds::ComentariosIa::ChaveDaConta.de(@agent.account).nil?
  end

  def motor_da_resposta(**turno)
    return ::Autonomia::Agents::Answerer.new(**turno).answer if venda.nil?

    @resposta_da_venda = VENDA::Resposta.new(venda: venda, **turno)
    result = @resposta_da_venda.answer
    guardar_a_venda
    passa_e_compra?(result) ? sem_passagem(result) : result
  end

  def guardar_a_venda
    dados = o_que_ela_disse
    care = venda.care_de(dados[:produto])
    message = mensagem_da_vez
    return if message.nil? || care.nil?

    guardado = VENDA::Registrar.new(conversation: @conversation, care: care, message: message).call(dados)
    guardado.avisos.each { |caso| VENDA::AvisarJob.perform_later(guardado.sale.id, caso) }
    @equipe_sabe = [guardado.avisos.any?, @resposta_da_venda.sem_resposta?].any?
    @compra_avisada = guardado.avisos.include?('wants')
  rescue StandardError => e
    falhou_na_venda(e)
  end

  # O modelo pediu a passagem no turno em que a compra virou aviso, e alguém recebe esse aviso. Sem aviso novo (ela insiste, ou a dona já
  # falou com ela), a passagem é a que conta.
  def passa_e_compra?(result)
    return false unless @compra_avisada && result&.handoff&.dig(:should)

    VENDA::QuemRecebe.new(account: @conversation.account, conversation: @conversation).pessoas('wants').any?
  rescue StandardError => e
    falhou_na_venda(e)
    false
  end

  def sem_passagem(result)
    ::Autonomia::Agents::AnswerResult.new(
      reply: result.reply, confidence: result.confidence, handoff: { should: false, reason: nil }, used_knowledge: result.used_knowledge,
      answered_from_knowledge: result.answered_from_knowledge, raw_reply: result.raw_reply, error: result.error, interacao: result.interacao
    )
  end

  # Ficou sem resposta: a dona é avisada como de um preço que a atendente não sabe. Só marcar a empresa num story (#4011) não é
  # pergunta: ali quem avisa a equipe é a nota da marcação.
  def o_que_ela_disse
    dados = @resposta_da_venda.dados
    return dados if so_marcou? || dados.empty? || !@resposta_da_venda.sem_resposta?

    dados.merge(perguntou_preco_que_nao_sei: true, produto: dados[:produto] || dados[:falado])
  end

  # A última mensagem dela que este turno leu, inclusive a que chegou no meio.
  def mensagem_da_vez
    lidas = @delivery&.lidas_no_turno.to_a
    (@conversation.messages.incoming.where(id: lidas).reorder(:id).last if lidas.any?) || recent_messages.reverse.find(&:incoming?)
  end

  # -> { 'ofereceu' => id do cuidado } e { 'parou' => true }, os que valem.
  def dados_da_fala
    care = venda.care_de(@resposta_da_venda.dados[:falado]) if @resposta_da_venda&.dados.to_h[:ofereci] == true
    { 'ofereceu' => care&.id, 'parou' => passa_sem_nada_a_dizer? || nil }.compact
  end

  def marca_da_venda
    dados = dados_da_fala
    dados.empty? ? {} : { VENDA::MARCA => dados }
  end

  # A fala que saiu inteira agora.
  def depois_da_fala_da_venda(outcome)
    VENDA::DepoisDaFala.call(@conversation, @agent_inbox, dados_da_fala) if outcome.message.present?
  end

  # O turno acabou sem fala (a IA falhou ou nada passou na conferência), e a pessoa não fica esperando. A atendente que não tem o que
  # dizer passa a conversa. Com a venda ativa, a equipe é avisada pela mensagem dela, se este turno ainda não avisou.
  def passar_sem_resposta
    return if venda.nil? || turno_segue?

    venda.parou? ? passar_a_que_parou : avisar_sem_fala
  rescue StandardError => e
    falhou_na_venda(e)
  end

  def passar_a_que_parou
    VENDA::DepoisDaFala.call(@conversation, @agent_inbox, { 'parou' => true }) if passa_sem_nada_a_dizer?
  end

  def avisar_sem_fala
    message = mensagem_da_vez unless @equipe_sabe || so_marcou?
    VENDA::SemRespostaJob.perform_later(message.id) if message
  end

  def so_marcou? = marcacao.present? && marcacao.so_ela?

  def falhou_na_venda(erro)
    Rails.logger.warn("[comentarios_ia] venda: falhou no turno agent=#{@agent.id} conversation=#{@conversation.id} #{erro.class}")
    ChatwootExceptionTracker.new(erro, account: @conversation.account).capture_exception
  end
end
