# A ligação da agente de IA terminou mal (#3606): caiu, acabou o crédito, a voz do cliente não chegou, o áudio não abriu
# ou a ponte parou. A equipe nunca fica sem saber, e é sempre nesta ordem:
#
# 1. a equipe recebe uma nota privada com o motivo e o próximo passo: chamar o cliente por escrito nesta conversa;
# 2. a equipe é avisada pelo mesmo caminho da ligação que cai (Voz::AvisoAEquipe: Atribuição, passagem ou administradores).
#    Sem crédito, a IA de Atribuição (a mesma chave da conta) também não leria a conversa: a passagem é direta.
#
# Ao cliente não vai texto nosso (R19 do Rodrigo: o cliente só lê o que o modelo escreveu; guarda em
# spec/services/autonomia/insurance/receita/sem_texto_fixo_ao_cliente_spec.rb). Quem segue com ele por escrito é o
# agente de texto, com a memória da ligação, ou a pessoa da equipe.
#
# Uma falha num passo vai ao log e ao rastreador e não impede os outros. Uma vez por ligação: a marca MARCA no registro,
# tomada sob a trava, segura a ponte e a varredura (SemPonte) de repetirem.
module Waha::Ligacoes::Ia::FimRuim
  MOTIVOS = %i[sem_credito ia_caiu motor_sumiu sem_som sem_audio ponte_parou].freeze
  RAZAO = 'ai_unavailable'.freeze
  MARCA = 'fim_ruim'.freeze

  module_function

  def avisar!(call:, agent:, motivo:)
    raise ArgumentError, "motivo do fim ruim desconhecido: #{motivo}" unless MOTIVOS.include?(motivo)
    return Rails.logger.info("[voz] fim ruim já tratado call=#{call.id}") unless marcar(call, motivo)

    conversa = call.conversation
    deixar_nota(conversa, agent, motivo)
    avisou = avisar_equipe(conversa, agent, motivo)
    Rails.logger.info("[voz] fim ruim call=#{call.id} motivo=#{motivo} avisou=#{avisou}")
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
  def deixar_nota(conversa, agent, motivo)
    nota = [traduzir(conversa, "nota.#{motivo}", agente: agent.name), traduzir(conversa, 'retorno')].join(' ')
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
