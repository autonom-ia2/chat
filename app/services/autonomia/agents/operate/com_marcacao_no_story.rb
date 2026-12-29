# O LADO DO RESPONDER COM QUEM MARCOU A EMPRESA NUM STORY (#4011, `Operate::MarcacaoNoStory`). Incluído no `Operate::Responder`.
#
# - elogio: a fala sai como sempre, uma vez por dia.
# - reclamação: a fala e a passagem para a equipe na mesma transação. A fala promete a equipe, então só sai se a passagem deu certo.
# - em dúvida: a equipe é chamada pela regra da conta. Com `agente_so_informa`, a fala neutra sai como sempre e o aviso é o de
#   `handoff_if_signaled`. Sem ela, a fala e a passagem saem juntas, como na reclamação: em pedaços, a pessoa que recebesse a
#   conversa primeiro calaria a fala.
# - não viu: a fala neutra, uma vez por dia, e a conversa fica com o agente.
# A nota só a equipe lê, e não depende da passagem: em conta sem passagem configurada, é ela que avisa.
module Autonomia::Agents::Operate::ComMarcacaoNoStory
  NOTAS_DA_MARCACAO = 'conversations.messages.story_mention'.freeze

  private

  def marcacao
    return @marcacao if defined?(@marcacao)

    @marcacao = ::Autonomia::Agents::Operate::MarcacaoNoStory.do_turno(delivery: delivery, mensagens: current_turn_incoming)
  end

  def mensagens_para_ler
    ::Autonomia::Agents::Operate::MarcacaoNoStory.novas_primeiro(delivery: delivery, mensagens: do_turno_sem_lista)
  end

  # #4265: o anexo que veio por lista de transmissão não é lido nem transcrito para a pergunta.
  def do_turno_sem_lista
    current_turn_incoming.reject { |mensagem| ::Waha::ListaDeTransmissao.com_a_equipe?(mensagem) }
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
    marcacao.reclamacao? || (marcacao.em_duvida? && !agente_so_informa?) ? falar_e_passar(result) : deliver(result)
  end

  # A fala ANTES da passagem: o aviso da passagem sai na hora, sem esperar o commit. Uma mensagem só, sem voz nem pedaços. As guardas
  # são as de sempre, e a conversa que já esperava uma pessoa não é passada de novo. Sem return/break dentro do with_lock.
  def falar_e_passar(result)
    passou = false
    outcome = pdf_antes_no_canal
    outcome ||= @conversation.with_lock do
      parada_na_hora_de_postar || self.class::Result.replied(falar_antes_de_passar!(result)).tap { passou = passar_a_equipe! }
    end
    registrar_a_fala(result, outcome, passou)
    outcome
  rescue StandardError => e
    fala_sem_passagem(e, result)
  ensure
    result.handoff[:should] = false # a passagem foi decidida aqui: `handoff_if_signaled` não repete
  end

  # O retorno da mensagem roda depois do commit e, com uma pessoa já no nome, zeraria a espera do cliente. A resposta do robô não é a
  # da equipe: ele continua esperando.
  def falar_antes_de_passar!(result)
    post_reply!(result.reply, result.interacao, cartoes: marca_dos_cartoes).tap { |mensagem| mensagem.preserve_waiting_since = true }
  end

  # -> true quando passou. O robô assume o nome antes, se ninguém está nele: quem faz isso é o retorno da mensagem, que ainda não
  # rodou, e sem robô a passagem não deixa a marca de espera.
  def passar_a_equipe!
    return false if @conversation.bot_handoff_waiting?

    robo_no_nome!
    @conversation.bot_handoff!
    true
  end

  def registrar_a_fala(result, outcome, passou)
    return if outcome.message.blank?

    ::Autonomia::Agents::Operate::EventLogger.replied(agent: @agent, conversation: @conversation, result: result, message: outcome.message,
                                                      metadata: metadata_do_turno)
    registrar_a_passagem(result) if passou
  end

  def registrar_a_passagem(result)
    ::Autonomia::Agents::Operate::EventLogger.handed_off(agent: @agent, conversation: @conversation, result: result)
    ::Autonomia::Agents::NotaDoEncaminhamento.postar(@conversation)
  end

  # A fala foi desfeita junto com a passagem. A da dúvida não promete a equipe: sai sozinha. A da reclamação não sai: a nota avisa a
  # equipe, e o turno pode ser retomado.
  def fala_sem_passagem(erro, result)
    Rails.logger.warn("[autonomia][operate] fala_sem_passagem agent=#{@agent.id} conv=#{@conversation.id} #{erro.class}")
    ChatwootExceptionTracker.new(erro, account: @conversation.account).capture_exception
    @conversation.reload
    return deliver(result) if marcacao.em_duvida?

    registrar_silencio('fala_sem_passagem')
    soltar_posse
    nota_da_marcacao
    self.class::Result.silenced
  end

  # Depois da fala. A que não saiu porque a equipe respondeu, ou porque a pessoa escreveu de novo, não deixa marca: o próximo turno
  # lê a marcação outra vez. A de um turno que já tinha resposta (`replied` sem mensagem nem cadeia) também não. Na entrega em
  # pedaços, a marca é gravada com o 1º deles (`MarcacaoNoStory.gravar_do_meta`).
  def marcacao_respondida(result, outcome)
    return if marcacao.nil? || (outcome.message.blank? && !cadeia_agendada?)

    nota_da_marcacao(chamou_a_equipe: result.handoff[:should])
    guardar_a_marcacao unless cadeia_agendada?
  end

  # O turno calou. O sinal de silêncio ou a resposta vazia não escondem uma reclamação: a conversa passa para a equipe sem fala. Calar
  # não é agradecer: fora da repetida e da reclamação, a marcação fica sem valor. -> true quando a marcação teve desfecho.
  def marcacao_sem_fala(result, motivo)
    return if marcacao.nil? || outro_responde?

    desfecho = desfecho_sem_fala(result, motivo)
    return if desfecho == :outro_responde

    nota_da_marcacao(falhou: ia_falhou?(result))
    guardar_a_marcacao if desfecho == :tratada
    desfecho == :tratada
  rescue StandardError => e
    marcacao_falhou(e)
  end

  def desfecho_sem_fala(result, motivo)
    return passar_sem_fala(result) if marcacao.reclamacao?

    :tratada if motivo == 'marcacao_repetida'
  end

  # O Answerer não levanta o erro da IA: devolve um resultado sem fala, com o erro nele.
  def ia_falhou?(result)
    result.nil? || result.error.present?
  end

  # -> :tratada (a equipe ficou com a conversa, ou já estava), :outro_responde (alguém respondeu enquanto a trava não vinha: nem nota,
  # nem marca) ou nil. Se a passagem falhar, a nota sai do mesmo jeito, e a marcação segue sem valor para o próximo turno tratar.
  def passar_sem_fala(result)
    passou = nil
    @conversation.with_lock { passou = passar_a_equipe! unless outro_responde? }
    registrar_a_passagem(result) if passou
    passou.nil? ? :outro_responde : :tratada
  rescue StandardError => e
    marcacao_falhou(e)
    @conversation.reload
    soltar_posse
    nil
  end

  # As guardas da hora de postar, sem o silêncio delas: uma pessoa da equipe, outro agente, o turno da mensagem nova ou o que já
  # respondeu esta. A marcação é de quem responder.
  def outro_responde?
    !still_eligible? || turno_superado? || respondida_junto? || already_replied? || pessoa_respondeu?
  end

  # Com a conversa travada: dois turnos da mesma marcação não deixam a mesma nota.
  def nota_da_marcacao(**)
    @conversation.with_lock { deixar_a_nota(marcacao.nota(**)) }
  rescue StandardError => e
    marcacao_falhou(e)
  end

  def deixar_a_nota(chave)
    return if chave.nil?

    nota_para_a_equipe(I18n.with_locale(@conversation.account.locale) do
      nome = primeiro_nome(@conversation.contact.name) || I18n.t("#{::Autonomia::Agents::Operate::ComPessoaProxima::NOTAS}.someone")
      I18n.t("#{NOTAS_DA_MARCACAO}.#{chave}", name: nome)
    end)
    marcacao.gravar_nota(chave)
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
