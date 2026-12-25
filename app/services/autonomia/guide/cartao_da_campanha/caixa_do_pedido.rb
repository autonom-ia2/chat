# De qual caixa a campanha nova sai, quando o pedido não diz ou diz pela metade (#4085). O canal sai da própria caixa; sem
# caixa, vale a única da conta que serve. O que sobra é escolha da pessoa: o cartão pede (`CartaoDaCampanha#conserto`).
#
# O pedido é completado antes de virar cartão: o que ela lê é o que vai no toque, mesmo que a conta ganhe outra caixa depois.
class Autonomia::Guide::CartaoDaCampanha::CaixaDoPedido
  JORNADA = 'POST campaign_journey/campaigns'.freeze
  OFICIAL = 'whatsapp_cloud'.freeze
  API = 'whatsapp_api'.freeze
  SMS = 'sms'.freeze
  EMAIL = 'email'.freeze
  # Por onde cada ação manda.
  CANAIS = { JORNADA => [OFICIAL, API, SMS], 'POST campaigns' => [OFICIAL, SMS], 'POST whatsapp_api_campaigns' => [API] }.freeze
  # Quem escreve o pedido chama os dois WhatsApp pelo mesmo nome.
  WHATSAPP = 'whatsapp'.freeze
  # A jornada lê estes fora do `campaign`.
  NA_RAIZ = %i[channel campaign_import_id draft_id].freeze

  # Por onde a campanha desta caixa sai, no nome que a plataforma usa; nil quando ela não manda campanha.
  def self.canal_de(caixa)
    case caixa&.channel_type
    when 'Channel::Whatsapp' then caixa.channel.provider.presence_in([OFICIAL])
    when 'Channel::Api' then (API if caixa.channel.whatsapp_api_campaign_channel?)
    when 'Channel::Email' then EMAIL
    else (SMS if ::CampaignJourney::CampaignMarks.sms_inbox?(caixa))
    end
  end

  def initialize(account, acao)
    @account = account
    @acao = acao.to_s
  end

  def completar(dados)
    return dados unless CANAIS.key?(@acao)

    corpo = dados[:corpo].to_h.deep_symbolize_keys
    corpo = na_raiz(corpo) if jornada?
    campos = corpo.merge(corpo[:campaign].is_a?(Hash) ? corpo[:campaign] : {})
    # O convite no site também é `POST campaigns`, e aparece na página em vez de sair de um número.
    return dados if campos[:trigger_rules].present?

    dados.merge(corpo: com_a_caixa(corpo, campos))
  end

  # As caixas da conta por onde este pedido pode sair.
  def servem(campos)
    canais = possiveis(campos).select { |canal| ligado?(canal) }
    return [] if canais.empty?

    @account.inboxes.includes(:channel).select { |caixa| canais.include?(self.class.canal_de(caixa)) }
  end

  private

  def jornada? = @acao == JORNADA

  def na_raiz(corpo)
    return corpo unless corpo[:campaign].is_a?(Hash)

    corpo[:campaign].slice(*NA_RAIZ).merge(corpo).merge(campaign: corpo[:campaign].except(*NA_RAIZ))
  end

  def com_a_caixa(corpo, campos)
    return de_email(corpo) if jornada? && rascunho_de_email?(campos)

    achada = unica(campos)
    corpo = com_o_numero(corpo, achada.id) if achada
    return corpo unless jornada?

    corpo.merge({ channel: self.class.canal_de(achada || escolhida(campos)) || pedido(campos) }.compact)
  end

  def escolhida(campos) = (@account.inboxes.find_by(id: campos[:inbox_id]) if campos[:inbox_id].present?)

  def com_o_numero(corpo, id)
    corpo[:campaign].is_a?(Hash) ? corpo.merge(campaign: corpo[:campaign].merge(inbox_id: id)) : corpo.merge(inbox_id: id)
  end

  # A única caixa da conta por onde este pedido pode sair; nil quando há mais de uma, ou nenhuma.
  def unica(campos)
    return if campos[:inbox_id].present?

    caixas = servem(campos)
    caixas.first if caixas.one?
  end

  # O canal que esta ação não conhece não diz nada: valem todos os dela.
  def possiveis(campos)
    canal = pedido(campos)
    (CANAIS[@acao] & (canal == WHATSAPP ? [OFICIAL, API] : [canal])).presence || CANAIS[@acao]
  end

  # O modelo aprovado só existe no WhatsApp Oficial: com ele, vale mais que o canal escrito.
  def pedido(campos) = campos[:template_params].present? ? OFICIAL : campos[:channel].presence&.to_s

  # A caixa que veio junto não é a que manda o e-mail: o cartão não pode dizer o nome dela.
  def de_email(corpo)
    corpo = corpo.merge(campaign: corpo[:campaign].except(:inbox_id)) if corpo[:campaign].is_a?(Hash)
    corpo.except(:inbox_id).merge(channel: EMAIL)
  end

  # Só o e-mail tem assunto.
  def rascunho_de_email?(campos) = campos[:subject].present? && [nil, EMAIL].include?(pedido(campos))

  def ligado?(canal)
    case canal
    when OFICIAL then @account.feature_enabled?(:whatsapp_campaign)
    when API then ::WhatsappApiCampaigns::Config.enabled?
    else true
    end
  end
end
