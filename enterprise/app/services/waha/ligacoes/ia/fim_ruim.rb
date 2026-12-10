# A ligação da agente de IA terminou mal (#3606): caiu, acabou o crédito, a voz do cliente não chegou, o áudio não abriu
# ou a ponte parou. A equipe nunca fica sem saber, e é sempre nesta ordem:
#
# 1. a equipe é avisada pelo mesmo caminho da ligação que cai (Voz::AvisoAEquipe: Atribuição, passagem ou administradores).
#    Sem crédito, a IA de Atribuição (a mesma chave da conta) também não leria a conversa: a passagem é direta.
# 2. a equipe recebe uma nota privada com o motivo e o próximo passo, conforme quem segue com o cliente: se o dono ligou
#    `escreve_depois` (LigacoesDoAgente) e a conversa continua com a agente, ela escreve ao cliente (o turno de depois,
#    Voz::DepoisDaLigacao, #3606) e a nota diz isso; se não (opção desligada, sem crédito, ou a conversa passou para a
#    equipe), a nota pede à equipe que chame o cliente por escrito.
# 3. o turno de depois é pedido (menos sem crédito: a chave sem crédito não escreve). Com a opção desligada ele só
#    responde o que o cliente escreveu durante a ligação; se a conversa passou para uma pessoa, ele cala.
#
# Ao cliente não vai texto nosso (R19 do Rodrigo: o cliente só lê o que o modelo escreveu; guarda em
# spec/services/autonomia/insurance/receita/sem_texto_fixo_ao_cliente_spec.rb).
#
# Uma falha num passo vai ao log e ao rastreador e não impede os outros. Uma vez por ligação: a marca MARCA no registro,
# tomada sob a trava, segura a ponte e a varredura (SemPonte) de repetirem.
module Waha::Ligacoes::Ia::FimRuim
  MOTIVOS = %i[sem_credito ia_caiu motor_sumiu sem_som sem_audio ponte_parou].freeze
  # Os fins em que a agente escreve ao cliente depois (o turno de depois): todos, menos sem crédito.
  ESCREVE = (MOTIVOS - [:sem_credito]).freeze
  RAZAO = 'ai_unavailable'.freeze
  MARCA = 'fim_ruim'.freeze

  module_function

  def avisar!(call:, agent:, motivo:)
    raise ArgumentError, "motivo do fim ruim desconhecido: #{motivo}" unless MOTIVOS.include?(motivo)
    return Rails.logger.info("[voz] fim ruim já tratado call=#{call.id}") unless marcar(call, motivo)

    conversa = call.conversation
    avisou = avisar_equipe(conversa, agent, motivo)
    escreve = agente_escreve?(conversa, agent, motivo)
    deixar_nota(conversa, agent, motivo, escreve)
    Autonomia::Agents::Voz::DepoisDaLigacao.pedir(call) if ESCREVE.include?(motivo)
    Rails.logger.info("[voz] fim ruim call=#{call.id} motivo=#{motivo} avisou=#{avisou} agente_escreve=#{escreve}")
  end

  # O dono ligou `escreve_depois`, a conversa segue com a agente (ninguém da equipe nela) e o canal aceita a resposta
  # automática: o turno de depois vai escrever ao cliente. A Atribuição pode dar a conversa a alguém antes disso: aí o
  # turno cala, e quem a recebeu segue.
  def agente_escreve?(conversa, agent, motivo)
    return false unless ESCREVE.include?(motivo) && agent.ligacoes&.dig('escreve_depois') == true

    vinculo = Autonomia::Agents::Operate.eligible_agent_inbox(conversa.reload)
    vinculo.present? && vinculo.autonomia_agent_id == agent.id && conversa.can_reply_automatically?
  rescue StandardError => e
    falhou('quem segue com o cliente', conversa, e)
    false
  end

  def marcar(call, motivo)
    call.with_lock do
      next false if call.meta.to_h[MARCA]

      call.update!(meta: (call.meta || {}).merge(MARCA => motivo.to_s))
      true
    end
  end

  def avisar_equipe(conversa, agent, motivo)
    return Autonomia::Agents::Voz::AvisoAEquipe.passar!(agent, conversa) if motivo == :sem_credito

    Autonomia::Agents::Voz::AvisoAEquipe.avisar!(agent: agent, conversation: conversa, reason: RAZAO)
  end

  # A nota sai em nome do espelho da agente na caixa, como as do texto (o painel mostra quem escreveu).
  def deixar_nota(conversa, agent, motivo, escreve)
    retorno = escreve ? traduzir(conversa, 'retorno_da_agente', agente: agent.name) : traduzir(conversa, 'retorno')
    nota = [traduzir(conversa, "nota.#{motivo}", agente: agent.name), retorno].join(' ')
    Messages::MessageBuilder.new(
      nil, conversa,
      ActionController::Parameters.new(content: nota, message_type: 'outgoing', private: true, **autor(conversa, agent))
    ).perform
  rescue StandardError => e
    falhou('nota à equipe', conversa, e)
  end

  def autor(conversa, agent)
    bot = Autonomia::Agents::AgentInbox.kept.find_by(agent: agent, inbox_id: conversa.inbox_id)&.agent_bot_id
    remetente = bot ? { sender_type: 'AgentBot', sender_id: bot } : {}
    remetente.merge(content_attributes: { 'autonomia_agent_id' => agent.id })
  end

  def traduzir(conversa, chave, **valores)
    I18n.with_locale(conversa.account.locale) { I18n.t("autonomia.voz.fim_ruim.#{chave}", **valores) }
  end

  def falhou(passo, conversa, erro)
    Rails.logger.error("[voz] fim ruim: #{passo} falhou conv=#{conversa.id} #{erro.class}")
    ChatwootExceptionTracker.new(erro, account: conversa.account).capture_exception
  end
end
