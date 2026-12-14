# `waha_call` (chat#1709, fase 3): ligação pelo WhatsApp na caixa WAHA comum vira AVISO de atividade, e não mensagem
# do cliente (a IA respondia "Chamada de voz recebida"). A atividade não vai a webhook nem dispara a IA. Uma ligação =
# UMA linha na conversa, com o resumo em `waha_call_summary` (formato da tela do Frontend geral, #1702):
#   { call_id, outcome: missed | rejected | accepted (| ringing enquanto toca), is_video, at: ISO 8601, ended?: true }
# `ended: true` marca a ligação atendida que terminou; `at` é a hora da ligação: a do primeiro evento dela (o toque, ou
# o desfecho que chegou sem toque), no relógio do WhatsApp quando o conector manda `timestamp` (Waha::RichNative::
# EventTime), senão a hora em que chegou. O desfecho troca o texto e o outcome, e mantém o `at` da linha. Por dentro, o
# texto da linha segue o estado (ringing, missed, declined, answered, ended):
# - received: "Ligação de voz/vídeo recebida" (ringing). Fica VISÍVEL: na sessão do WAHA (aparelho vinculado), atender
#   ou recusar no celular da empresa chega como accepted/rejected_elsewhere, e o motor (GOWS) descarta esse fim; se
#   nenhum desfecho chegar, a linha da ligação continua na conversa.
# - o desfecho troca o texto da linha da mesma ligação (mesmo call_id), e a mensagem do desfecho vira atividade
#   escondida. Sem a linha (o desfecho chegou antes do toque, ou numa conversa nova), o desfecho vira a linha:
#   - accepted: "Ligação atendida no celular" (answered → accepted);
#   - rejected depois de atendida: "Ligação atendida e encerrada" (ended → accepted + ended);
#   - rejected por nós (by_me: recusada no celular da empresa ou pela API): "Ligação de voz/vídeo recusada" (declined →
#     rejected);
#   - rejected sem atender: "Ligação de voz/vídeo perdida" (missed).
# - toque que chega depois do desfecho não volta a linha para "recebida".
# Textos em config/locales/whatsapp_rich_native.*.yml (waha.call.*), no idioma da conta.
module Waha::RichNative::Inbound::Call
  SUMMARY_KEY = 'waha_call_summary'.freeze
  # Quantas atividades recentes da conversa olhar para achar a linha da mesma ligação.
  LOOKBACK = 20
  BY_MEDIA = %w[ringing missed declined].freeze
  # Estado interno (o texto da linha) => outcome gravado.
  OUTCOMES = { 'ringing' => 'ringing', 'missed' => 'missed', 'declined' => 'rejected', 'answered' => 'accepted',
               'ended' => 'accepted' }.freeze
  # Gravadas pelo atendimento no painel (#3502, Waha::Ligacoes::LinhaDaConversa): quem atendeu, quanto durou, se caiu e
  # se foi atendida no celular. Ficam quando um evento do conector reescreve a linha. Espera e passagem (#3512): quem
  # passou a ligação e, quando o cliente desligou na música, quantos segundos ele esperou. A ligação feita pelo
  # atendente (#3509) grava também a direção, quem ligou (`feita_por`: depois de passada, `agente` é o colega) e o
  # motivo de não ter falado. #3530: `agente_ia` (quem atendeu foi a agente de IA) e `ia_nao_atendeu` ({ nome, motivo }:
  # a agente ia atender e não pôde, por falta de chave ou de crédito na OpenAI).
  PAINEL_KEYS = %w[agente duracao caiu no_celular passada_por em_espera sem_ninguem direcao feita_por motivo agente_ia
                   ia_nao_atendeu].freeze

  module_function

  def apply(message, data)
    return unless data.is_a?(Hash) && data['call_id'].present?

    call_id = data['call_id'].to_s
    line = call_line(message.conversation, call_id)
    state = state_for(line, data)
    summary = summary(call_id, state, data['is_video'] == true, at_for(line, data))
    return show!(message, summary) if line.nil?

    update_line!(line) { |atual| summary.merge(atual.slice(*PAINEL_KEYS)) } unless state == 'ringing'
    Waha::RichNative::Inbound.hide!(message, 'call', SUMMARY_KEY => with_painel(summary, line))
  end

  # A hora da linha é a do primeiro evento; sem linha, a do evento que chegou.
  def at_for(line, data)
    line&.content_attributes.to_h.dig(SUMMARY_KEY, 'at').presence || Waha::RichNative::EventTime.iso8601(data['timestamp'])
  end

  # Mantém o que o painel gravou na linha (PAINEL_KEYS) quando o conector a reescreve.
  def with_painel(summary, line)
    summary.merge(line.content_attributes.to_h[SUMMARY_KEY].to_h.slice(*PAINEL_KEYS))
  end

  def summary(call_id, state, is_video, at)
    base = { 'call_id' => call_id, 'outcome' => OUTCOMES.fetch(state), 'is_video' => is_video, 'at' => at }
    state == 'ended' ? base.merge('ended' => true) : base
  end

  # O estado interno de um resumo gravado, ou nil.
  def state_of(summary)
    return unless summary.is_a?(Hash)
    return 'ended' if summary['ended'] == true

    OUTCOMES.key(summary['outcome'])
  end

  def state_for(line, data)
    previous = state_of(line&.content_attributes.to_h[SUMMARY_KEY])
    case data['event']
    when 'received' then previous || 'ringing'
    when 'accepted' then 'answered'
    else rejected_state(previous, data)
    end
  end

  def rejected_state(previous, data)
    return 'ended' if %w[answered ended].include?(previous)
    return 'declined' if data['by_me'] == true

    'missed'
  end

  # A linha visível da mesma ligação nesta conversa, ou nil.
  def call_line(conversation, call_id)
    return if conversation.nil?

    conversation.messages.where(message_type: :activity).reorder(id: :desc).limit(LOOKBACK).find do |activity|
      attributes = activity.content_attributes.to_h
      summary = attributes[SUMMARY_KEY]
      summary.is_a?(Hash) && summary['call_id'] == call_id && attributes[Waha::RichNative::Inbound::HIDDEN_KEY] != true
    end
  end

  def show!(message, summary)
    message.message_type = :activity
    message.private = false
    message.content = text_for(message.account, summary)
    message.content_attributes = message.content_attributes.to_h.merge(SUMMARY_KEY => summary)
  end

  # Grava a linha sob a trava dela. Com bloco, o resumo novo sai do gravado, relido ali (#3759): o conector e o painel
  # escrevendo ao mesmo tempo não apagam um o que o outro acabou de gravar (quem atendeu, quanto durou, se caiu).
  def update_line!(line, summary = nil)
    line.with_lock do
      summary = yield(line.content_attributes.to_h[SUMMARY_KEY].to_h) if block_given?
      line.content = text_for(line.account, summary)
      line.content_attributes = line.content_attributes.to_h.merge(SUMMARY_KEY => summary)
      line.save!(validate: false)
    end
  end

  def text_for(account, summary)
    painel = painel_text(account, summary)
    return painel if painel

    state = state_of(summary)
    key = "waha.call.#{state}"
    key = "#{key}_#{summary['is_video'] ? 'video' : 'voice'}" if BY_MEDIA.include?(state)
    I18n.t(key, locale: account.locale, default: I18n.t(key))
  end

  # Atendida pelo painel (#3502): o texto diz quem atendeu, ou que caiu. Feita pelo painel (#3509): quem ligou.
  def painel_text(account, summary)
    return if summary['agente'].blank?

    key = summary['caiu'] == true ? 'waha.call.painel_caiu' : 'waha.call.painel_atendida'
    nome = summary['agente']
    if summary['direcao'] == 'saida'
      key = 'waha.call.painel_feita'
      nome = summary['feita_por'].presence || nome
    end
    I18n.t(key, locale: account.locale, nome: nome, default: I18n.t(key, nome: nome))
  end
end
