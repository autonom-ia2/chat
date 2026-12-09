# A linha da ligação feita pelo atendente na conversa (#3509). Na recebida, quem cria a linha é o conector; na feita,
# o conector não cria nada, então o painel cria a linha quando o motor aceita ligar e a atualiza até o fim. Mesmo
# formato da recebida (`waha_call_summary`, Waha::RichNative::Inbound::Call), com `direcao: 'saida'`, quem ligou e o
# motivo de não ter falado: a conversa mostra "Ligação feita por Marina" e, embaixo, "3 min 12 s" ou "o cliente não
# atendeu". Atividade: não vai a webhook, não dispara a IA e não reabre a conversa (Waha::RichNative::CallReopen).
module Waha::Ligacoes::LinhaDeSaida
  SUMMARY_KEY = Waha::RichNative::Inbound::Call::SUMMARY_KEY
  # O `end_reason` do motor (contrato da #3509) vira o motivo da linha. O áudio que não subiu ou a sessão que parou
  # antes de o cliente atender é "a ligação caiu", como no cartão (stores/ligacoesWaha: estadoDoFim), nunca "não atendeu".
  MOTIVOS = {
    'busy' => 'ocupado', 'rejected_remote' => 'recusada', 'ringing_timeout' => 'nao_atendeu',
    'unreachable' => 'nao_chegou', 'cancelled_here' => 'cancelada',
    'agent_disconnected' => 'caiu', 'session_stopped' => 'caiu', 'media_failed' => 'caiu'
  }.freeze
  CAIU = Waha::Ligacoes::Status::CAIU

  module_function

  def criar!(call, agente)
    resumo = { 'call_id' => call.provider_call_id, 'outcome' => 'ringing', 'is_video' => false, 'at' => Time.current.iso8601,
               'direcao' => 'saida', 'agente' => agente.available_name, 'feita_por' => agente.available_name }
    linha = call.conversation.messages.build(account_id: call.account_id, inbox_id: call.inbox_id, message_type: :activity,
                                             content: Waha::RichNative::Inbound::Call.text_for(call.account, resumo),
                                             content_attributes: { SUMMARY_KEY => resumo })
    # Escrita interna: sem a marca, o Waha::RichNative::ContractGuard tira o `waha_call_summary` na criação.
    Waha::RichNative::InternalWrite.mark!(linha).save!
    linha
  end

  # O cliente atendeu.
  def atendeu!(call)
    atualizar!(call, 'outcome' => 'accepted')
  end

  # O fim, pelo status e pelo motivo do motor. `esperou`: o cliente desligou na música (#3512), em segundos (ou true).
  def terminou!(call, esperou: nil)
    if conversaram?(call)
      return atualizar!(call, 'outcome' => 'accepted', 'ended' => true, 'duracao' => call.duration_seconds, 'em_espera' => esperou)
    end

    outcome = call.end_reason == 'rejected_remote' ? 'rejected' : 'missed'
    # Fim sem motivo conhecido (o motor perdeu a ligação, o áudio não subiu): a linha ainda diz que não houve conversa.
    atualizar!(call, 'outcome' => outcome, 'motivo' => MOTIVOS.fetch(call.end_reason, MOTIVOS['ringing_timeout']))
  end

  # Houve conversa: o cliente atendeu (`started_at`), ou o motor encerrou como concluída com duração (o aviso de que
  # ele atendeu pode ter se perdido).
  def conversaram?(call)
    call.started_at.present? || (call.status == 'completed' && call.duration_seconds.to_i.positive?)
  end

  def atualizar!(call, mudancas)
    linha = achar(call)
    return if linha.nil?

    resumo = linha.content_attributes.to_h[SUMMARY_KEY].to_h.merge(mudancas)
    resumo['caiu'] = true if mudancas['ended'] && CAIU.include?(call.end_reason)
    Waha::RichNative::Inbound::Call.update_line!(linha, resumo.compact)
  end

  def achar(call)
    Waha::Ligacoes::LinhaDaConversa.achar(call.inbox, call.provider_call_id)
  end
end
