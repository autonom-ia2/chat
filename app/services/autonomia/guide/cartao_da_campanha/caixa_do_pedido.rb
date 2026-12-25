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
  # O canal do público salvo que cada um usa.
  NO_PUBLICO = { OFICIAL => 'whatsapp', API => 'whatsapp', SMS => 'sms', EMAIL => 'email' }.freeze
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

  # `account_user`: quem pede. Só vale a caixa que essa pessoa vê, como na lista de caixas.
  def initialize(account, acao, account_user)
    @account = account
    @acao = acao.to_s
    @account_user = account_user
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

  # As caixas que a pessoa vê e por onde este pedido chega a alguém. Se o público não recebe por nenhuma, vale a primeira: o
  # cartão pergunta quem recebe, em vez do número.
  def servem(campos)
    vistas = que_alcancam(a_vista, campos)
    vistas.empty? && motivo(campos) == :publico ? por_onde_sai(a_vista, campos).first(1) : vistas
  end

  # Por que nenhuma caixa serve; nil quando alguma serve.
  def motivo(campos)
    return if que_alcancam(a_vista, campos).any?
    return :acesso if que_alcancam(@account.inboxes, campos).any?
    # O número existe, mas a conta não manda campanha por esse canal.
    return :desligado if que_alcancam(@account.inboxes, campos, possiveis(campos)).any?

    publico_de_fora?(campos) ? :publico : :conectar
  end

  private

  def a_vista
    return @account.inboxes if @account_user&.permission_granted?('inbox_view')

    @account.inboxes.where(id: ::InboxMember.where(user_id: @account_user&.user_id).select(:inbox_id))
  end

  def ligados(campos) = possiveis(campos).select { |canal| ligado?(canal) }

  def por_onde_sai(caixas, campos, canais = ligados(campos))
    caixas.includes(:channel).select { |caixa| canais.include?(self.class.canal_de(caixa)) }
  end

  def que_alcancam(caixas, campos, canais = ligados(campos))
    recebidos = recebidos_por(publico_de(campos))
    caixas = por_onde_sai(caixas, campos, canais)
    recebidos ? caixas.select { |caixa| recebidos.include?(NO_PUBLICO[self.class.canal_de(caixa)]) } : caixas
  end

  # O público não recebe pelos números da conta, ou por nenhum canal deste pedido: conectar outro não resolve.
  def publico_de_fora?(campos)
    recebidos = recebidos_por(publico_de(campos))
    return false if recebidos.nil?

    por_onde_sai(@account.inboxes, campos).any? || !recebidos.intersect?(NO_PUBLICO.values_at(*possiveis(campos)))
  end

  def publico_de(campos)
    @account.campaign_imports.campaign_flows.find_by(id: campos[:campaign_import_id]) if jornada?
  end

  # Os canais em que o público salvo tem gente, ou em que falta a conta; nil quando não dá para saber (a lista antiga, ou a
  # que ainda está sendo salva).
  def recebidos_por(publico)
    return unless publico&.audience? && ::CampaignJourney::AudienceCampaignCreator::READY_STATUSES.include?(publico.status)

    publico.channels.to_h.select { |_, canal| canal.to_h['enabled'] == true && canal['count']&.to_i != 0 }.keys
  end

  def jornada? = @acao == JORNADA

  def na_raiz(corpo)
    return corpo unless corpo[:campaign].is_a?(Hash)

    corpo[:campaign].slice(*NA_RAIZ).merge(corpo).merge(campaign: corpo[:campaign].except(*NA_RAIZ))
  end

  def com_a_caixa(corpo, campos)
    return de_email(corpo) if jornada? && de_email?(campos)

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

  # O modelo aprovado só existe no WhatsApp Oficial: com ele, vale mais que o canal escrito. E só o e-mail tem assunto.
  def pedido(campos)
    return OFICIAL if campos[:template_params].present?

    campos[:channel].presence&.to_s || (EMAIL if campos[:subject].present?)
  end

  # Sem assunto, a caixa escolhida vale mais que o canal escrito.
  def de_email?(campos)
    pedido(campos) == EMAIL && (campos[:subject].present? || [nil, EMAIL].include?(self.class.canal_de(escolhida(campos))))
  end

  # A caixa que veio junto não é a que manda o e-mail: o cartão não pode dizer o nome dela.
  def de_email(corpo)
    corpo = corpo.merge(campaign: corpo[:campaign].except(:inbox_id)) if corpo[:campaign].is_a?(Hash)
    corpo.except(:inbox_id).merge(channel: EMAIL)
  end

  def ligado?(canal)
    case canal
    when OFICIAL then @account.feature_enabled?(:whatsapp_campaign)
    when API then ::WhatsappApiCampaigns::Config.enabled?
    else true
    end
  end
end
