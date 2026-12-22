json.id resource.display_id
json.uuid resource.uuid
json.inbox_id resource.inbox_id
json.contact_last_seen_at resource.contact_last_seen_at.to_i
json.status resource.status
json.agent_last_seen_at resource.agent_last_seen_at.to_i
json.messages do
  # #3595: o _message lê a conversa, os anexos e quem mandou de cada mensagem; o anexo recebido lê a caixa, e a prévia do PDF
  # (ConversaCanal::PreviaDoPdfNoAnexo) lê a conta do anexo e, com o gerador ligado, os anexos do blob (o mesmo preload da
  # ficha, #3113). Sem o preload, conversa de grupo com milhares de mensagens fazia milhares de consultas por pedido. A resposta
  # não muda.
  anexos = [:account, { file_attachment: { blob: { attachments: { record: :account } } } }]
  json.array! resource.messages.chat.preload(:conversation, :inbox, attachments: anexos, sender: { avatar_attachment: :blob }) do |message|
    json.partial! 'public/api/v1/models/message', formats: [:json], resource: message
  end
end
# Sem a relação (#4009), como no _message. O resto da resposta não muda.
json.contact resource.contact.as_json(except: %w[relacao relacao_marcada_em relacao_marcada_por_id])
