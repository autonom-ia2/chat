module Crm
  class WhatsappGroupDetector
    NON_DIRECT_JID_SUFFIXES = %w[@g.us @broadcast @newsletter].freeze
    WHATSAPP_CHANNEL_TYPES = %w[Channel::Whatsapp Channel::Api].freeze

    # Non-1:1 WhatsApp JIDs (WAHA/Evolution): groups end with @g.us, broadcasts
    # with @broadcast (incl. status@broadcast), channels with @newsletter.
    # Scoped to WhatsApp-capable channels so email/web ids never match.
    def self.group_conversation?(conversation)
      return false unless WHATSAPP_CHANNEL_TYPES.include?(conversation&.inbox&.channel_type)

      chat_id(conversation).to_s.strip.downcase.end_with?(*NON_DIRECT_JID_SUFFIXES)
    end

    # WAHA's Chatwoot app creates the contact through the public inbox API without
    # a source_id, so the contact_inbox gets a random uuid and the WhatsApp chat id
    # lives on the contact (#1276). First one present wins (chat_id, jid, source_id);
    # `waha_whatsapp_lid` is left out: @lid is 1:1 only (Waha::ContactChatId).
    def self.chat_id(conversation)
      Waha::ContactChatId.primary(conversation.contact, contact_inbox: conversation.contact_inbox)
    end
    private_class_method :chat_id

    # O mesmo critério de `group_conversation?` em SQL, para a lista de conversas (#3943): condição sobre a linha de
    # `conversations`, com o chat id na mesma ordem (chat_id, jid, source_id) e só nos canais de WhatsApp.
    def self.group_sql
      Conversation.sanitize_sql_array([<<~SQL.squish, { channels: WHATSAPP_CHANNEL_TYPES, suffixes: NON_DIRECT_JID_SUFFIXES.map { |s| "%#{s}" } }])
        (conversations.inbox_id IN (SELECT id FROM inboxes WHERE channel_type IN (:channels)) AND EXISTS (
          SELECT 1 FROM contacts grupo
          LEFT JOIN contact_inboxes grupo_vinculo ON grupo_vinculo.id = conversations.contact_inbox_id
          WHERE grupo.id = conversations.contact_id
            AND LOWER(COALESCE(
              NULLIF(TRIM(grupo.custom_attributes ->> '#{Waha::ContactChatId::CHAT_ID}'), ''),
              NULLIF(TRIM(grupo.custom_attributes ->> '#{Waha::ContactChatId::JID}'), ''),
              TRIM(grupo_vinculo.source_id)
            )) LIKE ANY (ARRAY[:suffixes])
        ))
      SQL
    end
  end
end
