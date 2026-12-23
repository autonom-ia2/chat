# O LADO DO RESPONDER COM QUEM MARCOU A EMPRESA NUM STORY (#4011, `Operate::MarcacaoNoStory`). Incluído no `Operate::Responder`.
#
# - elogio: a fala sai como sempre, uma vez por dia.
# - reclamação: a fala e a passagem para a equipe na mesma transação. A fala promete a equipe, então só sai se a passagem deu certo.
# - em dúvida: a fala neutra sai como sempre, e a equipe é chamada pela regra da conta (`handoff_if_signaled`).
# - não viu: a fala neutra, uma vez por dia, e a conversa fica com o agente.
# A nota só a equipe lê, e não depende da passagem: em conta sem passagem configurada, é ela que avisa.
module Autonomia::Agents::Operate::ComMarcacaoNoStory
  NOTAS_DA_MARCACAO = 'conversations.messages.story_mention'.freeze

  private

  def marcacao
    return @marcacao if defined?(@marcacao)

    @marcacao = ::Autonomia::Agents::Operate::MarcacaoNoStory.do_turno(delivery: delivery, recentes: recent_messages)
  end

  # Com o que o leitor de mídia abriu: só vale depois de `media`.
  def marcacao_lida
    media
    marcacao&.tap { |lida| lida.leitor = @leitor_de_midia }
  end

  def motivo_da_marcacao
    'marcacao_repetida' if marcacao&.repetida?
  end

  # `deliver`, com o que a marcação pede antes.
  def entregar(result)
    return deliver(result) if marcacao.nil?

    marcacao.sinalizar(result)
    marcacao.reclamacao? ? falar_e_passar(result) : deliver(result)
  end

  # A fala ANTES da passagem: o aviso da passagem sai na hora, sem esperar o commit. Uma mensagem só, sem voz nem pedaços. As guardas
  # são as de sempre, e a conversa que já esperava uma pessoa não é passada de novo. Sem return/break dentro do with_lock.
  def falar_e_passar(result)
    passou = false
    outcome = @conversation.with_lock do
      parada_na_hora_de_postar || self.class::Result.replied(falar_da_reclamacao!(result)).tap { passou = passar_a_reclamacao! }
    end
    registrar_a_reclamacao(result, outcome, passou)
    outcome
  rescue StandardError => e
    reclamacao_sem_passagem(e)
  ensure
    result.handoff[:should] = false # a passagem foi decidida aqui: `handoff_if_signaled` não repete
  end

  # O retorno da mensagem roda depois do commit e, com uma pessoa já no nome, zeraria a espera do cliente. A resposta do robô não é a
  # da equipe: ele continua esperando.
  def falar_da_reclamacao!(result)
    post_reply!(result.reply, result.interacao, cartoes: marca_dos_cartoes).tap { |mensagem| mensagem.preserve_waiting_since = true }
  end

  # -> true quando passou. O robô assume o nome antes, se ninguém está nele: quem faz isso é o retorno da mensagem, que ainda não
  # rodou, e sem robô a passagem não deixa a marca de espera.
  def passar_a_reclamacao!
    return false if @conversation.bot_handoff_waiting?

    @conversation.update!(ai_assignee: @agent_inbox.agent_bot) if @conversation.assignee_agent_bot_id.nil?
    @conversation.bot_handoff!
    true
  end

  def registrar_a_reclamacao(result, outcome, passou)
    return if outcome.message.blank?

    ::Autonomia::Agents::Operate::EventLogger.replied(agent: @agent, conversation: @conversation, result: result, message: outcome.message,
                                                      metadata: metadata_do_turno)
    return unless passou

    ::Autonomia::Agents::Operate::EventLogger.handed_off(agent: @agent, conversation: @conversation, result: result)
    ::Autonomia::Agents::NotaDoEncaminhamento.postar(@conversation)
  end

  # A fala foi desfeita junto com a passagem. A nota avisa a equipe, e o turno pode ser retomado.
  def reclamacao_sem_passagem(erro)
    Rails.logger.warn("[autonomia][operate] reclamacao_sem_passagem agent=#{@agent.id} conv=#{@conversation.id} #{erro.class}")
    ChatwootExceptionTracker.new(erro, account: @conversation.account).capture_exception
    @conversation.reload
    registrar_silencio('reclamacao_sem_passagem')
    soltar_posse
    nota_da_marcacao
    self.class::Result.silenced
  end

  # Depois da fala. A que não saiu porque a equipe respondeu, ou porque a pessoa escreveu de novo, não deixa marca: o próximo turno
  # lê a marcação outra vez.
  def marcacao_respondida(result, outcome)
    return if marcacao.nil? || outcome.status != :replied

    nota_da_marcacao(chamou_a_equipe: result.handoff[:should])
    guardar_a_marcacao
  end

  # O turno calou. O sinal de silêncio ou a resposta vazia não escondem uma reclamação: a conversa passa para a equipe sem fala.
  def marcacao_sem_fala(result, motivo)
    return if marcacao.nil? || outro_responde?
    return nota_da_marcacao(falhou: true) if motivo == 'ia_falhou'

    passar_a_conversa(result) if marcacao.reclamacao?
    nota_da_marcacao
    guardar_a_marcacao unless self.class::SILENCIOS_DE_FALHA.include?(motivo)
  rescue StandardError => e
    marcacao_falhou(e)
  end

  # Uma pessoa da equipe, outro agente ou o turno da mensagem nova: a marcação é de quem responder.
  def outro_responde?
    !still_eligible? || turno_superado? || pessoa_respondeu?
  end

  def nota_da_marcacao(**)
    chave = marcacao.nota(**)
    return if chave.nil?

    nota_para_a_equipe(I18n.with_locale(@conversation.account.locale) do
      nome = primeiro_nome(@conversation.contact.name) || I18n.t("#{::Autonomia::Agents::Operate::ComPessoaProxima::NOTAS}.someone")
      I18n.t("#{NOTAS_DA_MARCACAO}.#{chave}", name: nome)
    end)
    marcacao.gravar_nota
  rescue StandardError => e
    marcacao_falhou(e)
  end

  def guardar_a_marcacao
    marcacao.gravar_valor
  rescue StandardError => e
    marcacao_falhou(e)
  end

  # A nota e a marca nunca derrubam a resposta que já saiu.
  def marcacao_falhou(erro)
    Rails.logger.warn("[autonomia][operate] marcacao_no_story_falhou agent=#{@agent.id} conv=#{@conversation.id} #{erro.class}")
    ChatwootExceptionTracker.new(erro, account: @conversation.account).capture_exception
    nil
  end
end
