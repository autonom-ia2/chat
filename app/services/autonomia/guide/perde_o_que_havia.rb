# Pedidos que apagam o que o desfazer não traz de volta, conforme o que o registro já tem (#4085): a campanha com
# destinatários, o Decisor com decisões, a etapa com cards. Sem isso dentro, a mesma ação tem desfazer e segue na hora.
class Autonomia::Guide::PerdeOQueHavia < Autonomia::Guide::RegraDoPedido
  REGRAS = {
    'DELETE crm/stages/:id' => :etapa_com_cards?,
    'DELETE ctwa_tracked_links/:id' => :link_com_cliques_demais?,
    'DELETE campaigns/:id' => :campanha_com_destinatarios?,
    'DELETE email_campaigns/campaigns/:id' => :email_com_destinatarios?,
    'POST email_campaigns/campaigns/:id/cancel' => :email_por_enviar?,
    'POST email_campaigns/ai/generate' => :email_ja_escrito?,
    'POST whatsapp_api_campaigns/:id/cancel' => :whatsapp_por_enviar?,
    'DELETE autonomia/decisores/:id' => :decisor_com_decisoes?,
    'DELETE conversations/:conversation_id/messages/:id' => :mensagem_some_do_cliente?,
    'POST inboxes/:inbox_id/csat_template' => :modelo_da_pesquisa_trocado?,
    'POST portals/:portal_id/articles/bulk_actions/translate' => :traducao_por_cima?
  }.freeze

  # Com `target_stage_id`, os cards mudam de etapa por SQL: o desfazer devolveria a etapa vazia.
  def etapa_com_cards?
    valores['target_stage_id'].present? && account.crm_cards.exists?(stage_id: caminho[:id])
  end

  # Até o que o caderno guarda, os cliques voltam com o link; acima disso, não.
  def link_com_cliques_demais?
    maximo = ::Autonomia::Guide::Diario::Pendurados::MAXIMO
    ::Ctwa::TrackedLinkClick.where(account_id: account.id, tracked_link_id: caminho[:id]).limit(maximo + 1).count > maximo
  end

  # Os destinatários da campanha do canal são da edição Enterprise.
  def campanha_com_destinatarios?
    campanha = account.campaigns.find_by(display_id: caminho[:id])
    campanha.respond_to?(:campaign_recipients) && campanha.campaign_recipients.exists?
  end

  def email_com_destinatarios? = email(caminho[:id])&.email_campaign_recipients&.exists?
  def email_por_enviar? = email(caminho[:id])&.email_campaign_recipients&.pending&.exists?

  # Com `base_mjml`, a IA só propõe; sem ele, escreve por cima do e-mail.
  def email_ja_escrito? = valores['base_mjml'].blank? && email(valores['campaign_id'])&.body_mjml.present?

  def whatsapp_por_enviar?
    campanha = account.whatsapp_api_campaigns.find_by(id: caminho[:id])
    campanha.present? && campanha.whatsapp_api_campaign_recipients.exists?(status: %i[pending sending])
  end

  def decisor_com_decisoes? = ::Autonomia::Decisor.find_by(account_id: account.id, id: caminho[:id])&.decisoes&.exists?

  # Apagada também no WhatsApp do cliente, ou com um arquivo, que sai junto.
  def mensagem_some_do_cliente?
    conversa = account.conversations.find_by(display_id: caminho[:conversation_id])
    mensagem = conversa&.messages&.find_by(id: caminho[:id])
    mensagem.present? && (::Waha::RichNative::Revocable.for(mensagem) || mensagem.attachments.exists?)
  end

  # O modelo anterior é apagado na Meta (ou na Twilio) antes de criar o novo.
  def modelo_da_pesquisa_trocado?
    account.inboxes.find_by(id: caminho[:inbox_id])&.csat_config.to_h['template'].present?
  end

  def traducao_por_cima? = ligado?(valores['force'])

  private

  def email(id) = ::EmailCampaign.find_by(account_id: account.id, id: id)
end
