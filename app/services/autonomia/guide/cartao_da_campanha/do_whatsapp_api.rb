# A campanha do WhatsApp API: nova (o corpo do pedido) ou a que já existe (retomar, cancelar).
class Autonomia::Guide::CartaoDaCampanha::DoWhatsappApi < Autonomia::Guide::CartaoDaCampanha::Leitura
  CAMPOS = %w[title inbox_id template_id message_body scheduled_at audience].freeze

  def existe? = @id.nil? || gravada.present?
  def pede_publico? = true
  def falta_a_caixa? = canal_da(caixa) != 'whatsapp_api'
  def para_no_meio? = true
  def por_etiqueta? = gravada.nil?
  def nome = gravada ? gravada.title : @valores['title']
  def canal = caixa_e_canal(caixa, 'whatsapp_api')
  def contados = @valores.keys & CAMPOS

  # Quem ainda não recebeu; antes da hora marcada a lista de pessoas não existe, e vale o público escolhido.
  def para_quem
    return pelas_etiquetas(@valores['audience']) unless gravada
    return do_publico_escolhido if gravada.scheduled?

    # O envio interrompido no meio volta para a fila ao retomar, e cancela junto.
    total = contar { gravada.whatsapp_api_campaign_recipients.where(status: %i[pending sending]).count }
    faltam(total, ja_saiu: gravada.sent_count.to_i.positive?)
  end

  # A plataforma recusa esta campanha sem hora: sem ela, a linha não aparece. A hora é lida no fuso da conta, como no envio.
  def quando
    return agora if gravada

    quando_sai(hora) if hora
  rescue ArgumentError
    nil
  end

  def mensagem
    return legivel(gravada.message_body.to_s) if gravada

    legivel(modelo&.body.presence || @valores['message_body'].to_s)
  end

  def segunda = (da_segunda(caixa, segunda_gravada(ligacao)) if gravada)
  def divisao = como_dividiu(ligacao)

  private

  def hora = (fuso.parse(@valores['scheduled_at'].to_s) unless gravada)

  def ligacao = (@ligacao ||= ::CampaignAudienceLink.for_campaign(gravada))

  def publico_salvo = ligacao&.campaign_import

  def do_publico_escolhido
    publico_salvo ? pelo_publico(publico_salvo, 'whatsapp') : pelas_etiquetas(gravada.audience)
  end

  def gravada
    return if @id.nil?

    @gravada ||= @account.whatsapp_api_campaigns.find_by(id: @id)
  end

  def caixa
    @caixa ||= gravada ? gravada.inbox : @account.inboxes.find_by(id: @valores['inbox_id'])
  end

  def modelo
    return if caixa.nil? || @valores['template_id'].blank?

    @account.whatsapp_api_message_templates.active.for_inbox(caixa.id).find_by(id: @valores['template_id'])
  end
end
