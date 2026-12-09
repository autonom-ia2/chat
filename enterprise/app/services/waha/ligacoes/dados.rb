# O que o navegador recebe de uma ligação da caixa WAHA (#3502): no toque (voice_call.incoming), ao atender, ao
# recarregar a página no meio da ligação e na ligação em curso que impede outra (#3509). A direção diz ao painel se a
# ligação foi feita pelo atendente: retomada, ela volta como feita, com as ações dela ("Tentar de novo").
module Waha::Ligacoes::Dados
  module_function

  def de(call)
    contato = call.contact
    {
      id: call.id, call_id: call.provider_call_id, provider: 'waha', account_id: call.account_id,
      conversation_id: call.conversation_id, conversation_display_id: call.conversation.display_id,
      inbox_id: call.inbox_id, inbox_name: call.inbox.name, status: call.display_status, direction: call.direction_label,
      started_at: call.started_at&.to_i, accepted_by_agent_id: call.accepted_by_agent_id,
      caller: { name: contato&.name, phone: contato&.phone_number, avatar: contato&.avatar_url },
      passada_por: call.meta.to_h['passada_por']
    }.merge(Waha::Ligacoes::Espera.dados(call))
  end
end
