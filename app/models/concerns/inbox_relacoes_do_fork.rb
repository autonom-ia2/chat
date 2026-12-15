# O que o fork pendura na caixa e sai em segundo plano quando ela é apagada (CRM e API oficial do WhatsApp).
# Incluído no mesmo ponto do Inbox em que as associações ficavam: a ordem dos callbacks de destroy não muda.
# O que precisa sair pela app, antes do DELETE, fica em InboxDoFork.
module InboxRelacoesDoFork
  extend ActiveSupport::Concern

  included do
    has_many :crm_pipeline_inboxes, class_name: 'Crm::PipelineInbox', dependent: :destroy_async
    has_one :crm_inbox_setting, class_name: 'Crm::InboxSetting', dependent: :destroy_async
    has_many :crm_cards, class_name: 'Crm::Card', dependent: :nullify
    has_many :whatsapp_api_campaigns, dependent: :destroy_async
    has_many :whatsapp_api_message_templates, dependent: :destroy_async
  end
end
