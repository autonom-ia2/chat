# A ligação da agente de IA terminou mal (#3606): caiu, acabou o crédito, a voz do cliente não chegou, o áudio não abriu
# ou a ponte parou. Ninguém fica no silêncio, e é sempre nesta ordem:
#
# 1. o cliente recebe no WhatsApp uma mensagem fixa (catálogo, sem IA: sem crédito a IA nem responderia) para seguir por
#    escrito. Ela nunca diz que é IA nem fala de gravação. Fora da janela do canal (`can_reply?`) não sai, e a nota diz;
# 2. a equipe recebe uma nota privada com o motivo e se o cliente foi chamado por escrito (nenhum modelo lê nota privada);
# 3. a equipe é avisada pelo mesmo caminho da ligação que cai (Voz::AvisoAEquipe: Atribuição, passagem ou administradores).
#    Sem crédito, a IA de Atribuição (a mesma chave da conta) também não leria a conversa: a passagem é direta.
#
# Uma falha num passo vai ao log e ao rastreador e não impede os outros. Uma vez por ligação: a marca MARCA no registro,
# tomada sob a trava, segura a ponte e a varredura (SemPonte) de repetirem.
module Waha::Ligacoes::Ia::FimRuim
  MOTIVOS = %i[sem_credito ia_caiu motor_sumiu sem_som sem_audio ponte_parou].freeze
  # A mensagem ao cliente por motivo; os outros dizem que a ligação caiu.
  AO_CLIENTE = { sem_som: 'sem_som', sem_audio: 'sem_audio' }.freeze
  RAZAO = 'ai_unavailable'.freeze
  MARCA = 'fim_ruim'.freeze

  module_function

  def avisar!(call:, agent:, motivo:)
    raise ArgumentError, "motivo do fim ruim desconhecido: #{motivo}" unless MOTIVOS.include?(motivo)
    return Rails.logger.info("[voz] fim ruim já tratado call=#{call.id}") unless marcar(call, motivo)

    conversa = call.conversation
    remetente = autor(conversa, agent)
    escreveu = escrever_ao_cliente(conversa, remetente, motivo)
    deixar_nota(conversa, remetente, agent, motivo, escreveu)
    avisou = avisar_equipe(conversa, agent, motivo)
    Rails.logger.info("[voz] fim ruim call=#{call.id} motivo=#{motivo} escreveu=#{escreveu} avisou=#{avisou}")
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

  # true quando a mensagem saiu para o cliente.
  def escrever_ao_cliente(conversa, autor, motivo)
    return false unless conversa.can_reply?

    texto = traduzir(conversa, "cliente.#{AO_CLIENTE.fetch(motivo, 'caiu')}")
    publicar(conversa, autor, texto, privada: false)
    true
  rescue StandardError => e
    falhou('mensagem ao cliente', conversa, e)
    false
  end

  def deixar_nota(conversa, autor, agent, motivo, escreveu)
    nota = [traduzir(conversa, "nota.#{motivo}", agente: agent.name),
            traduzir(conversa, escreveu ? 'retorno.escrito' : 'retorno.sem_retorno')].join(' ')
    publicar(conversa, autor, nota, privada: true)
  rescue StandardError => e
    falhou('nota à equipe', conversa, e)
  end

  # As mensagens saem em nome do espelho da agente na caixa, como as do texto (o painel mostra quem escreveu).
  def autor(conversa, agent)
    bot = Autonomia::Agents::AgentInbox.kept.find_by(agent: agent, inbox_id: conversa.inbox_id)&.agent_bot_id
    remetente = bot ? { sender_type: 'AgentBot', sender_id: bot } : {}
    remetente.merge(content_attributes: { 'autonomia_agent_id' => agent.id })
  end

  def publicar(conversa, autor, texto, privada:)
    Messages::MessageBuilder.new(
      nil, conversa,
      ActionController::Parameters.new(content: texto, message_type: 'outgoing', private: privada, **autor)
    ).perform
  end

  def traduzir(conversa, chave, **valores)
    I18n.with_locale(conversa.account.locale) { I18n.t("autonomia.voz.fim_ruim.#{chave}", **valores) }
  end

  def falhou(passo, conversa, erro)
    Rails.logger.error("[voz] fim ruim: #{passo} falhou conv=#{conversa.id} #{erro.class}")
    ChatwootExceptionTracker.new(erro, account: conversa.account).capture_exception
  end
end
