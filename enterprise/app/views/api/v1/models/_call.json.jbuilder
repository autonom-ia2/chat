json.id call.id
json.call_id call.provider_call_id
json.provider call.provider
json.status call.display_status
json.direction call.direction_label
json.duration_seconds call.duration_seconds
json.end_reason call.end_reason
json.started_at call.started_at&.to_i
json.created_at call.created_at.to_i
json.message_id call.message_id
json.recording_url call.recording_url
json.merge! call.gravacao_e_resumo.slice(:gravacao, :resumo)
json.transcript call.transcript

json.conversation do
  json.id call.conversation_id
  json.display_id call.conversation.display_id
end

json.inbox do
  json.id call.inbox_id
  json.name call.inbox.name
  json.channel_type call.inbox.channel_type
  json.medium call.inbox.channel.try(:medium)
end

# #3606 (P4): a agente de IA que atendeu (sem pessoa da equipe): o nome vem carregado pelo controller, uma vez por página.
agente_ia_id = call.meta.to_h[Waha::Ligacoes::Ia::Atendimento::MARCA]
agente_ia_nome = local_assigns.fetch(:agentes_ia, {})[agente_ia_id] if agente_ia_id
if agente_ia_nome
  json.agente_ia do
    json.id agente_ia_id
    json.name agente_ia_nome
  end
end

if call.accepted_by_agent
  json.agent do
    json.id call.accepted_by_agent.id
    json.name call.accepted_by_agent.available_name
    json.avatar call.accepted_by_agent.avatar_url
  end
else
  json.agent nil
end

contact = call.contact
if contact
  json.contact do
    json.id contact.id
    json.name contact.name
    json.phone_number contact.phone_number
    json.avatar contact.avatar_url
  end
else
  json.contact nil
end
