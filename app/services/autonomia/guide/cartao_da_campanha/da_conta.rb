# A campanha da própria caixa: WhatsApp Oficial, SMS ou o convite no site (`campaigns`). Ao mudar, mostra como ela vai ficar.
class Autonomia::Guide::CartaoDaCampanha::DaConta < Autonomia::Guide::CartaoDaCampanha::Leitura
  CAMPOS = %w[title message scheduled_at audience template_params trigger_rules enabled trigger_only_during_business_hours].freeze
  CANAIS = { 'Whatsapp' => 'whatsapp', 'Sms' => 'sms', 'Twilio SMS' => 'sms', 'Website' => 'site' }.freeze

  def existe? = campanha.present?
  # Trocar só o nome, ou a hora, não pede para completar o que a pessoa não mexeu: ela confirma o que pediu.
  def pede_publico? = caixa.present? && !no_site? && mexe_em?('audience')
  def falta_a_caixa? = caixa.nil? && campanha.trigger_rules.blank?
  def pede_mensagem? = mexe_em?('message', 'template_params')
  def por_etiqueta? = publico.nil?
  def ja_marcada? = campanha.persisted?
  # A campanha por etiqueta sai a qualquer hora: só a do público salvo passa por `CampaignJourney::RecipientTracking`.
  def espera_o_horario? = publico.present?
  def nome = campanha.title
  def canal = CANAIS[tipo] ? caixa_e_canal(caixa, CANAIS[tipo]) : caixa&.name
  def contados = @valores.keys & [*CAMPOS, 'inbox_id', 'sender_id']

  def para_quem
    return visitante if no_site?
    # Quantas pessoas a etiqueta alcança depende da caixa.
    return if caixa.nil?

    oficial = caixa if tipo == 'Whatsapp'
    return pelas_etiquetas(campanha.audience, caixa: oficial) unless publico

    menos(pelo_publico(publico, CANAIS[tipo]), titulos(itens_do(campanha.audience, oficial), FORA))
  end

  def sai? = !no_site?
  def volta = no_site? && envia? ? texto('volta.site') : super

  def quando
    return quando_sai(hora) unless no_site?

    return texto('no_site_desligada') unless campanha.enabled?

    segundos = inteiro(campos(campanha.trigger_rules)['time_on_page']).to_i
    aparece = segundos.positive? ? texto('no_site_depois', count: segundos) : texto('no_site')
    campanha.trigger_only_during_business_hours? ? "#{aparece}, #{texto('so_no_horario')}" : aparece
  end

  def assina = (@account.users.find_by(id: @valores['sender_id'])&.name if @valores['sender_id'])

  def mensagem
    (do_modelo(caixa, campanha.template_params, variaveis) if tipo == 'Whatsapp') || legivel(campanha.message.to_s)
  end

  # No WhatsApp Oficial, sem modelo ninguém recebe; se ele está aprovado, o disparo confere na Meta. O botão de link que
  # muda de pessoa para pessoa, sem o endereço, a Meta recusa.
  def incompleta?
    return true if super
    return false unless manda? && caixa&.channel.is_a?(::Channel::Whatsapp)

    parametros = campos(campanha.template_params)
    modelo = modelo_da(caixa, parametros)
    modelo.nil? || falta_no_modelo?(caixa, modelo, parametros) || botao_sem_endereco?(modelo, parametros)
  end

  def segunda = da_segunda(caixa, segunda_gravada(ligacao), parametros: campanha.template_params, variaveis: variaveis)

  def divisao = como_dividiu(ligacao)

  # A mensagem de quem conversou nas últimas 24 horas (#1335), que sai no lugar do modelo. As condições são as do envio.
  def texto_livre
    return unless publico && ::CampaignJourney::ConversaAberta.enabled?(@account)
    return if ::Whatsapp::Templates::SendableFormat.offer_format?(modelo_da(caixa, campos(campanha.template_params)))

    livre = ::CampaignFreeText.find_by(account_id: @account.id, campaign_id: campanha.id)
    legivel(livre.content.to_s) if livre
  end

  private

  def botao_sem_endereco?(modelo, parametros)
    botoes = Array(campos(parametros[:processed_params])[:buttons])
    botoes_com_variavel(modelo).any? { |indice| campos(botoes[indice])[:parameter].blank? }
  end

  def mexe_em?(*campos) = !@acao.start_with?('PATCH ', 'PUT ') || @valores.keys.intersect?(campos)
  def hora = (campanha.scheduled_at unless no_site?)
  def publico = ligacao&.campaign_import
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
    endereco = campos(campanha.trigger_rules)['url']
    endereco.present? ? texto('visitante_de', endereco: endereco) : texto('visitante')
  end
end
