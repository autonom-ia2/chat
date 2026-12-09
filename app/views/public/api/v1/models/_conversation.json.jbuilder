json.id resource.display_id
json.uuid resource.uuid
json.inbox_id resource.inbox_id
json.contact_last_seen_at resource.contact_last_seen_at.to_i
json.status resource.status
json.agent_last_seen_at resource.agent_last_seen_at.to_i
json.messages do
  # #3595: o _message lê a conversa, os anexos e quem mandou de cada mensagem; o anexo recebido lê a caixa, e a conta vem junto
  # de mensagem, anexo e contato. Sem o preload, conversa de grupo com milhares de mensagens fazia milhares de consultas por
  # pedido. A resposta não muda. (Pessoa da equipe não tem `account`: o preload polimórfico a pula.)
  json.array! resource.messages.chat.preload(:conversation, :inbox, :account, attachments: [:account, { file_attachment: :blob }],
                                                                              sender: [:account, { avatar_attachment: :blob }]) do |message|
    json.partial! 'public/api/v1/models/message', formats: [:json], resource: message
  end
end
json.contact resource.contact
