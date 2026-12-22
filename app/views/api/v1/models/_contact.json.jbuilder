json.additional_attributes resource.additional_attributes
json.availability_status resource.availability_status
json.email resource.email
json.id resource.id
json.name resource.name
json.phone_number resource.phone_number
json.blocked resource.blocked
# Recusa de mensagens ativas (chat#713): só leitura aqui; grava-se pelos caminhos próprios, não pela edição comum.
json.opted_out_at resource.opted_out_at&.to_i
json.opt_out_source resource.opt_out_source
json.identifier resource.identifier
# Lead ou cliente (#1144): só leitura aqui; grava-se pelo ganho do card ou por Contacts::CustomersController.
json.contact_type resource.contact_type
json.customer_since resource.customer_since&.to_i
json.company_id resource.company_id if Current.account&.feature_enabled?('companies')
# O selo "Pessoa próxima" (#4009), nos mesmos lugares do selo "Cliente"; o "quando" como em Contact#push_event_data.
if Crm::Relacao.proxima_ligada?(Current.account)
  json.relacao resource.relacao
  json.relacao_marcada_em resource.relacao_marcada_em&.to_i
end
json.thumbnail resource.avatar_url
json.custom_attributes resource.custom_attributes
json.last_activity_at resource.last_activity_at.to_i if resource[:last_activity_at].present?
json.created_at resource.created_at.to_i if resource[:created_at].present?
# we only want to output contact inbox when its /contacts endpoints
if defined?(with_contact_inboxes) && with_contact_inboxes.present?
  json.contact_inboxes do
    json.array! resource.contact_inboxes do |contact_inbox|
      json.partial! 'api/v1/models/contact_inbox', formats: [:json], resource: contact_inbox
    end
  end
end
