# O lado do painel de uma caixa WAHA: a caixa, o canal e o que o liga ao conector no motor. A criação saiu do InboxProvisioner sem
# mudança de conteúdo (#3390).
class Waha::InboxProvisioner::LocalInbox
  def initialize(account:, phone:, display_name:, ai_agent:, config:)
    @account = account
    @phone = phone
    @display_name = display_name
    @ai_agent = ai_agent
    @config = config
  end

  def create!
    app_id = new_app_id
    channel = @account.api_channels.create!(
      webhook_url: @config.callback_url(@phone, app_id),
      additional_attributes: {
        'provider' => 'waha',
        'session' => @phone,
        'app_id' => app_id,
        'phone_numbers_app_id' => new_phone_numbers_app_id,
        Waha::RichNative::Inbound::OWNER_KEY => Current.user&.id,
        'kind' => @ai_agent ? 'ai' : 'human',
        # Já nasce marcada como caixa de campanha WhatsApp API — uma caixa WAHA É, por definição,
        # uma caixa de WhatsApp API; sem isto o seletor de campanha (filtra por campaign_channel_type)
        # nunca a enxerga e o disparo "one-click" fica inacessível.
        'campaign_channel_type' => Channel::Api::WHATSAPP_API_CAMPAIGN_CHANNEL_TYPE,
        'whatsapp_api_provider' => Channel::Api::WHATSAPP_API_CAMPAIGN_PROVIDER,
        Waha::InboxProvisioner::PENDING_KEY => true
      }
    )
    @account.inboxes.create!(name: name, channel: channel, lock_to_single_conversation: true)
  end

  # A ligação da caixa cujo lado remoto vai ser refeito. Os ids que ela tinha ficam. O dono passa a ser o do token que o conector
  # leva: é por ele que o painel reconhece o conector (Waha::RichNative::Inbound). Grava antes de falar com o motor: sem sessão, isto
  # não faz diferença, e um pedido cortado no meio não deixa a sessão nova com a caixa apontando para outro lugar. Deu erro, volta ao
  # que era.
  def relinking(channel, token)
    before = channel.slice(:webhook_url, :additional_attributes)
    relink!(channel, token)
    yield
  rescue StandardError
    channel.update!(before)
    raise
  end

  private

  def relink!(channel, token)
    attrs = channel.additional_attributes.to_h.except(Waha::InboxProvisioner::PENDING_KEY)
    link = { 'app_id' => attrs['app_id'].presence || new_app_id,
             'phone_numbers_app_id' => attrs['phone_numbers_app_id'].presence || new_phone_numbers_app_id,
             Waha::RichNative::Inbound::OWNER_KEY => AccessToken.find_by(token: token, owner_type: 'User')&.owner_id }
    channel.update!(webhook_url: @config.callback_url(@phone, link['app_id']), additional_attributes: attrs.merge(link.compact))
  end

  # IA: nome = telefone (automação depende). Humano: nome livre, telefone na sessão.
  def name
    return @phone if @ai_agent

    @display_name.presence || @phone
  end

  def new_app_id
    "app_#{SecureRandom.hex(16)}"
  end

  def new_phone_numbers_app_id
    "br_#{SecureRandom.hex(16)}"
  end
end
