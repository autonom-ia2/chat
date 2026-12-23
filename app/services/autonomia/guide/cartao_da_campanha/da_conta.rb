# A campanha da própria caixa: WhatsApp Oficial, SMS ou o convite no site (`campaigns`). Ao mudar, mostra como ela vai ficar.
class Autonomia::Guide::CartaoDaCampanha::DaConta < Autonomia::Guide::CartaoDaCampanha::Leitura
  CAMPOS = %w[title message scheduled_at audience template_params trigger_rules enabled trigger_only_during_business_hours].freeze
  CANAIS = { 'Whatsapp' => 'whatsapp', 'Sms' => 'sms', 'Twilio SMS' => 'sms', 'Website' => 'site' }.freeze

  def existe? = campanha.present?
  def nome = campanha.title
  def canal = CANAIS[tipo] ? caixa_e_canal(caixa, CANAIS[tipo]) : caixa&.name
  def contados = @valores.keys & [*CAMPOS, 'inbox_id', 'sender_id']

  def para_quem
    return visitante if no_site?

    publico = ligacao&.campaign_import
    publico ? pelo_publico(publico, CANAIS[tipo]) : pelas_etiquetas(campanha.audience, caixa: (caixa if tipo == 'Whatsapp'))
  end

  def quando
    return quando_sai(campanha.scheduled_at) unless no_site?

    return texto('no_site_desligada') unless campanha.enabled?

    segundos = campanha.trigger_rules.to_h['time_on_page'].to_i
    aparece = segundos.positive? ? texto('no_site_depois', count: segundos) : texto('no_site')
    campanha.trigger_only_during_business_hours? ? "#{aparece}, #{texto('so_no_horario')}" : aparece
  end

  def assina = (@account.users.find_by(id: @valores['sender_id'])&.name if @valores['sender_id'])

  def mensagem
    (do_modelo(caixa, campanha.template_params, variaveis) if tipo == 'Whatsapp') || legivel(campanha.message.to_s)
  end

  def segunda = da_segunda(caixa, segunda_gravada(ligacao), parametros: campanha.template_params, variaveis: variaveis)

  private

  def variaveis = do_publico(ligacao&.variable_bindings, ligacao&.variable_defaults)

  # `:id` de campaigns é o número que a conta vê (display_id), e não o do banco.
  def campanha
    @campanha ||= (@id ? @account.campaigns.find_by(display_id: @id) : ::Campaign.new(account_id: @account.id))&.tap do |lida|
      lida.assign_attributes(@valores.slice(*CAMPOS))
    end
  end

  # O público salvo da campanha que veio de `campaign_journey`; nil na campanha por etiqueta e na nova.
  def ligacao
    return @ligacao if defined?(@ligacao)

    @ligacao = (::CampaignAudienceLink.for_campaign(campanha) if campanha.persisted?)
  end

  # A caixa do pedido só vale se for desta conta.
  def caixa
    return @caixa if defined?(@caixa)

    @caixa = @valores['inbox_id'] ? @account.inboxes.find_by(id: @valores['inbox_id']) : campanha.inbox
  end

  def tipo = caixa&.inbox_type
  def no_site? = tipo == 'Website'

  def visitante
    endereco = campanha.trigger_rules.to_h['url']
    endereco.present? ? texto('visitante_de', endereco: endereco) : texto('visitante')
  end
end
