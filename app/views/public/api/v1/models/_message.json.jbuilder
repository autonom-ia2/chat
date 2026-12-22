json.id resource.id
json.content resource.content
json.message_type resource.message_type_before_type_cast
json.content_type resource.content_type
json.content_attributes resource.content_attributes
json.created_at resource.created_at.to_i
json.conversation_id resource.conversation.display_id
json.attachments resource.attachments.map(&:push_event_data) if resource.attachments.present?
# Sem `relacao` (#4009): quem lê aqui é o próprio contato, e ele não vê como a conta o marcou (Message#merge_sender_attributes).
json.sender resource.sender.push_event_data.except(:relacao, :relacao_marcada_em) if resource.sender
