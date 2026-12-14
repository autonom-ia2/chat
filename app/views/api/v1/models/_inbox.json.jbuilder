json.id resource.id
json.avatar_url resource.try(:avatar_url)
json.channel_id resource.channel_id
json.name resource.name
json.channel_type resource.channel_type
json.greeting_enabled resource.greeting_enabled
json.greeting_message resource.greeting_message
json.working_hours_enabled resource.working_hours_enabled
json.enable_email_collect resource.enable_email_collect
json.csat_survey_enabled resource.csat_survey_enabled
json.csat_config resource.csat_config
json.enable_auto_assignment resource.enable_auto_assignment
json.auto_assignment_config resource.auto_assignment_config
json.out_of_office_message resource.out_of_office_message
json.working_hours resource.weekly_schedule
json.timezone resource.timezone
json.callback_webhook_url resource.callback_webhook_url
json.allow_messages_after_resolved resource.allow_messages_after_resolved
json.lock_to_single_conversation resource.lock_to_single_conversation
json.sender_name_type resource.sender_name_type
json.business_name resource.business_name

if resource.portal.present?
  json.help_center do
    json.name resource.portal.name
    json.slug resource.portal.slug
  end
end

## Channel specific settings
## TODO : Clean up and move the attributes into channel sub section

json.tweets_enabled resource.channel.try(:tweets_enabled) if resource.twitter?
json.provider_name resource.channel.try(:provider_name) if resource.facebook? || resource.instagram? || resource.tiktok?

## WhatsApp API (conector via motor externo) — sinaliza a aba/conexão dedicada
json.waha_provider resource.channel.try(:waha_provider?) || false
# #2211: o número do WhatsApp do celular (a tela mostra por onde a mensagem sai). Ver Waha::NumeroDoCelular.
json.waha_phone_number Waha::NumeroDoCelular.de(resource.channel) if resource.channel.try(:waha_provider?)
# #3326: o WhatsApp desta caixa caiu, e desde quando (nulo: nunca foi visto conectado). Ver Waha::Conexao.
if resource.channel.try(:waha_provider?)
  json.waha_desconectada resource.waha_conexao_aberta&.queda? || false
  json.waha_desconectada_desde resource.waha_conexao_aberta&.desde&.to_i if resource.waha_conexao_aberta&.queda?
  # #3419: por que caiu (`banned` ou `engine_issue`), para o menu dizer "WhatsApp bloqueado" ou "em conserto".
  json.waha_motivo resource.waha_conexao_aberta&.motivo_vigente if resource.waha_conexao_aberta&.queda?
  # #3614: nunca visto conectado e ainda sem queda confirmada (criado agora, QR não lido). A queda só se confirma em duas
  # conferências; até lá a lista de canais diria "Funcionando". A volta (Waha::Conexao#fechar!) já abre a linha nova com
  # conectada_em, então a caixa que voltou não entra aqui.
  json.waha_nunca_conectada resource.waha_conexao_aberta.nil? ||
                            (resource.waha_conexao_aberta.conectada_em.nil? && !resource.waha_conexao_aberta.queda?)
  # #3651: nunca visto conectado e sem nenhuma conversa: só neste canal a jornada de conectar oferece "apagar e começar
  # de novo" sem a lista do que vai junto. Caixa antiga, que caiu antes de existir o registro da conexão, tem conversa.
  # A conversa técnica do conector não conta: ela existe desde o primeiro QR Code (Waha::IntegracaoDoConector).
  json.waha_sem_conversas !resource.conversations.fora_da_integracao_whatsapp.exists? if resource.waha_conexao_aberta&.conectada_em.nil?
  # #3502: a conta tem as ligações pelo painel (a aba Ligações aparece e diz se a caixa já pode ligar a chave).
  json.waha_ligacoes_na_conta Waha::Ligacoes::Chave.new(resource).na_conta? if ChatwootApp.enterprise?
end

## WebWidget Attributes
json.allowed_domains resource.channel.try(:allowed_domains)
json.widget_color resource.channel.try(:widget_color)
json.website_url resource.channel.try(:website_url)
json.hmac_mandatory resource.channel.try(:hmac_mandatory)
json.welcome_title resource.channel.try(:welcome_title)
json.welcome_tagline resource.channel.try(:welcome_tagline)
json.web_widget_script resource.channel.try(:web_widget_script)
json.website_token resource.channel.try(:website_token)
json.selected_feature_flags resource.channel.try(:selected_feature_flags)
json.reply_time resource.channel.try(:reply_time)
if resource.web_widget?
  json.hmac_token resource.channel.try(:hmac_token) if Current.account_user&.permission_granted?('token_manage')
  json.pre_chat_form_enabled resource.channel.try(:pre_chat_form_enabled)
  json.pre_chat_form_options resource.channel.try(:pre_chat_form_options)
  json.continuity_via_email resource.channel.try(:continuity_via_email)
  # #3753: o botão do chat no site (canto, jeito e texto), guardado no canal.
  json.bubble_position resource.channel.bubble_position
  json.bubble_type resource.channel.bubble_type
  json.launcher_title resource.channel.launcher_title
  # #3687 e #3753 (A): a última vez que o chat carregou no site (só a origem) e se o código de lá traz o botão escrito.
  json.site_last_seen_at resource.channel.site_last_seen_at&.to_i
  json.site_last_seen_origin resource.channel.site_last_seen_origin
  json.site_bubble_in_code resource.channel.site_bubble_in_code
end

## Facebook Attributes
if resource.facebook?
  json.page_id resource.channel.try(:page_id)
  json.reauthorization_required resource.channel.try(:reauthorization_required?)
end

## Instagram Attributes
json.reauthorization_required resource.channel.try(:reauthorization_required?) if resource.instagram?
json.instagram_id resource.channel.try(:instagram_id) if resource.instagram?

## Tiktok Attributes
if resource.tiktok?
  json.business_id resource.channel.try(:business_id)
  json.reauthorization_required resource.channel.try(:reauthorization_required?)
end

## Twitter Attributes
json.profile_id resource.channel.try(:profile_id) if resource.twitter?

## LINE Attributes
json.line_channel_id resource.channel.try(:line_channel_id) if resource.channel_type == 'Channel::Line'

## Twilio Attributes
json.messaging_service_sid resource.channel.try(:messaging_service_sid)
json.phone_number resource.channel.try(:phone_number)
if resource.sms? && Current.account_user&.administrator?
  json.provider_config resource.channel.provider_config.to_h.slice('account_id', 'application_id', 'client_id')
  json.bandwidth_oauth_enabled resource.channel.oauth?
end
json.medium resource.channel.try(:medium) if resource.twilio?
if resource.twilio?
  json.content_templates resource.channel.try(:content_templates)
  if Current.account_user&.administrator?
    json.auth_token resource.channel.try(:auth_token)
    json.account_sid resource.channel.try(:account_sid)
    json.api_key_sid resource.channel.try(:api_key_sid)
  end
end

if resource.email?
  ## Email Channel Attributes
  json.email resource.channel.try(:email)
  json.forwarding_enabled ENV.fetch('MAILER_INBOUND_EMAIL_DOMAIN', '').present?
  json.forward_to_email resource.channel.try(:forward_to_email) if ENV.fetch('MAILER_INBOUND_EMAIL_DOMAIN', '').present?
  if Current.account_user&.administrator? && defined?(with_branded_email_layout) && with_branded_email_layout.present? &&
     Current.account.feature_enabled?(:branded_email_templates)
    json.branded_email_layout resource.branded_email_layout
  end

  # Whoever reconnects the mailbox (integration_manage) sees how it connects; the passwords pasted from the mail
  # provider only go back to administrators, and a blank one on save keeps the stored one (#2027).
  ## IMAP
  if Current.account_user&.permission_granted?('integration_manage')
    json.imap_login resource.channel.try(:imap_login)
    json.imap_password resource.channel.try(:imap_password) if Current.account_user&.administrator?
    json.imap_address resource.channel.try(:imap_address)
    json.imap_port resource.channel.try(:imap_port)
    json.imap_enabled resource.channel.try(:imap_enabled)
    json.imap_enable_ssl resource.channel.try(:imap_enable_ssl)
    json.imap_authentication resource.channel.try(:imap_authentication)
  end

  # Says only that the mailbox disconnected, so whoever sees the inbox knows (#2027).
  if resource.channel.try(:microsoft?) || resource.channel.try(:google?) || resource.channel.try(:legacy_google?)
    json.reauthorization_required resource.channel.try(:provider_config).empty? || resource.channel.try(:reauthorization_required?)
  end
  # #3794 — por que caiu: `chave_recusada` leva à troca da chave, não a entrar de novo. #3715: `envio_recusado`
  # quando só as respostas não saem.
  json.email_motivo_da_queda resource.channel.motivo_do_aviso
  # #3793 PR 7 (q1): desde quando a leitura falha de um jeito que volta sozinho. A tela só avisa depois de 15 minutos.
  json.email_instavel_desde resource.channel.instavel_desde&.iso8601
  # #3793 PR 7 (q8, q9): o dia em que vence o segredo da chave da Microsoft da conta (só a data, nunca a chave).
  if (chave_da_conta = resource.channel.chave_da_conta)
    json.email_chave_vence_em chave_da_conta.segredo_vence_em_data&.iso8601
    json.email_chave_vence_estimado chave_da_conta.segredo_vence_estimado?
  end

  ## SMTP
  if Current.account_user&.permission_granted?('integration_manage')
    json.smtp_login resource.channel.try(:smtp_login)
    json.smtp_password resource.channel.try(:smtp_password) if Current.account_user&.administrator?
    json.smtp_address resource.channel.try(:smtp_address)
    json.smtp_port resource.channel.try(:smtp_port)
    json.smtp_enabled resource.channel.try(:smtp_enabled)
    json.smtp_domain resource.channel.try(:smtp_domain)
    json.smtp_enable_ssl_tls resource.channel.try(:smtp_enable_ssl_tls)
    json.smtp_enable_starttls_auto resource.channel.try(:smtp_enable_starttls_auto)
    json.smtp_openssl_verify_mode resource.channel.try(:smtp_openssl_verify_mode)
    json.smtp_authentication resource.channel.try(:smtp_authentication)
  end
end

## API Channel Attributes
if resource.api?
  json.hmac_token resource.channel.try(:hmac_token) if Current.account_user&.permission_granted?('token_manage')
  json.secret resource.channel.try(:secret) if Current.account_user&.permission_granted?('token_manage')
  # #3325: the connector details of a WhatsApp API inbox only go to whoever manages channels. See Waha::DadosDoConector.
  json.webhook_url resource.channel.try(:webhook_url) if Waha::DadosDoConector.ve?(resource.channel, Current.account_user)
  json.inbox_identifier resource.channel.try(:identifier)
  json.additional_attributes Waha::DadosDoConector.atributos(resource.channel, Current.account_user)
end

json.provider resource.channel.try(:provider)

if resource.channel_type == 'Channel::Email'
  json.calendar_enabled resource.channel.try(:calendar_enabled?)
  json.calendar_scope_granted resource.channel.try(:calendar_scope_granted?)
  json.calendar_identity resource.channel.try(:calendar_organizer_email)
end

## Telegram Attributes
json.bot_name resource.channel.try(:bot_name) if resource.telegram?

### WhatsApp Channel
if resource.whatsapp?
  message_templates = resource.channel.try(:message_templates)
  json.message_templates message_templates.is_a?(Array) ? message_templates : []
  json.provider_config resource.channel.try(:provider_config) if Current.account_user&.administrator?
  # #3669 (C1): quem tem integration_manage e não é administrador entra de novo no WhatsApp oficial pela caixa certa.
  # Só os dois IDs da Meta, que não dão acesso a nada sozinhos; a chave e o resto do provider_config continuam só do
  # administrador.
  whatsapp_config = (resource.channel.try(:provider_config) || {}).to_h
  if Current.account_user&.permission_granted?('integration_manage') &&
     !Current.account_user.administrator? &&
     whatsapp_config['source'] == 'embedded_signup'
    json.reauthorization_ids whatsapp_config.slice('business_account_id', 'phone_number_id')
  end
  # Only says whether it is set; whoever may paste it (integration_manage, #2027) needs to know.
  if Current.account_user&.permission_granted?('integration_manage') &&
     ChatwootApp.chatwoot_cloud? &&
     whatsapp_config['source'] == 'embedded_signup'
    json.business_management_token_configured resource.channel.try(:business_management_token).present?
  end
  # #3748: em coexistência a Calling da Meta não é suportada: a tela mostra "Depois de 24 horas" e não a aba Ligações da
  # Meta; no Cloud direto, o contrário. `whatsapp_hibrido`: a caixa tem o Híbrido (o bloco "Atender ligações" da página
  # WhatsApp API pergunta a chave; sem as ligações na conta, 404).
  json.coexistencia resource.channel.coexistencia?
  json.whatsapp_hibrido WhatsappHybrid::Config.hybrid_inbox?(resource.id)
  # #3748 PR 5: o botão Ligar da conversa pergunta ao servidor (`waha_calls/destino`) só nas caixas que ligam para o
  # cliente: a híbrida, com as ligações pelo painel e a flag da saída na conta.
  if ChatwootApp.enterprise?
    json.ligar_pelo_hibrido resource.account.feature_enabled?(Waha::Ligacoes::Chave::FLAG) &&
                            Waha::Ligacoes::Caixa.hibrida?(resource) && Waha::Ligacoes::Caixa.liga_para_o_cliente?(resource)
  end
  # Only show reauthorization for embedded signup; manual flow uses API keys, not OAuth
  json.reauthorization_required(
    whatsapp_config['source'] == 'embedded_signup' &&
    resource.channel.try(:reauthorization_required?)
  )
end

## Voice attributes for TwilioSms
if resource.twilio? && resource.channel.respond_to?(:voice_enabled?)
  json.voice_enabled resource.channel.voice_enabled?
  json.inbound_calls_enabled resource.channel.inbound_calls_enabled?
  json.recording_enabled resource.channel.try(:recording_enabled?)
  json.transcription_enabled resource.channel.try(:transcription_enabled?)
  if ChatwootApp.enterprise?
    greeting = Voice::CallAnnouncement.new(resource, :greeting)
    json.call_greeting_enabled greeting.enabled?
    json.call_greeting_message greeting.message
    json.call_greeting_audio_url greeting.audio.attached? ? url_for(greeting.audio) : nil
    unanswered = Voice::CallAnnouncement.new(resource, :unanswered)
    json.unanswered_call_message unanswered.message
    json.unanswered_call_audio_url unanswered.audio.attached? ? url_for(unanswered.audio) : nil
    json.unanswered_call_timeout_seconds resource.channel.unanswered_call_timeout_seconds
    # Empty while out-of-hours callers hear the missed-call message
    out_of_hours = Voice::CallAnnouncement.new(resource, :out_of_hours)
    json.out_of_hours_call_message out_of_hours.saved_message.to_s
    json.out_of_hours_call_audio_url out_of_hours.audio.attached? ? url_for(out_of_hours.audio) : nil
    json.partial! 'api/v1/models/call_routing', channel: resource.channel
  end
  json.account_auth_token_configured resource.channel.try(:account_auth_token_configured?) == true
  json.voice_configured resource.channel.try(:twiml_app_sid).present?
  json.has_api_key_secret resource.channel.try(:api_key_secret).present?
  if resource.channel.try(:twiml_app_sid).present?
    json.voice_call_webhook_url resource.channel.try(:voice_call_webhook_url)
    json.voice_status_webhook_url resource.channel.try(:voice_status_webhook_url)
  end
end

## Voice attribute for WhatsApp Cloud (only embedded-signup channels surface true)
if resource.channel_type == 'Channel::Whatsapp' && resource.channel.respond_to?(:voice_enabled?)
  json.voice_enabled resource.channel.voice_enabled?
  json.inbound_calls_enabled resource.channel.inbound_calls_enabled?
  json.recording_enabled resource.channel.try(:recording_enabled?)
  json.transcription_enabled resource.channel.try(:transcription_enabled?)
  json.partial! 'api/v1/models/call_routing', channel: resource.channel if ChatwootApp.enterprise?
  # #3759: a porta oficial fora do ar (Whatsapp::Ligacoes::SaudeDaPorta): o nome da agente que atende as ligações desta
  # caixa, que agora tocam para a equipe até a porta voltar, e a aba Ligações diz isso. Sem agente que atenda, nil.
  json.porta_fora Whatsapp::Ligacoes::PortaOficial.fora_na_caixa(resource) if ChatwootApp.enterprise?
  # #3761: o último pedido de ligações à Meta (Whatsapp::Ligacoes::PedidoDaMeta), para a aba Ligações dizer, em qualquer
  # visita, que a Meta recusou e por quê, ou quando pedimos de novo. Vazio enquanto ninguém pediu.
  json.calling_request resource.channel.calling_request.to_h.slice('status', 'reason', 'code', 'at', 'retry_at')
end

## Bandwidth SMS callback authentication
if resource.sms? && Current.account_user&.administrator?
  json.callback_auth_username Channel::Sms::CALLBACK_USERNAME
  json.callback_auth_password resource.channel.secret
  json.callback_auth_enforced resource.channel.callback_auth_enforced
end

## #3717: quem conectou o canal e quando, só na caixa aberta (show), que já passa por InboxPolicy#settings? (quem pode
## ver o canal). Na lista seria uma consulta por caixa. Sai do histórico de auditoria do Enterprise.
if ChatwootApp.enterprise? && defined?(with_quem_conectou) && with_quem_conectou.present?
  json.quem_conectou resource.quem_conectou
end
