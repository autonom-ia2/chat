# A cara da corretora na página "Meus seguros" (#4145). Vale a identidade das páginas de agendamento (logo e cor, com a
# logo do tema escuro), senão o kit de marca padrão da conta, senão o nome da conta. Nada de novo para configurar.
class Carteira::MeusSeguros::Marca
  include Rails.application.routes.url_helpers

  DIGITOS = '^0-9'.freeze

  def initialize(account)
    @account = account
  end

  def call
    { nome: @account.name, cor: identidade.data['color'] || kit&.appearance_data&.dig('site_palette', 'primary'),
      logo: endereco(logo), logoEscura: (endereco(identidade.logo_dark) if identidade.logo.attached?),
      logoOrigem: (@account.settings.to_h.dig('booking_identity', 'logo_dark_source') if identidade.logo.attached?) }
  end

  # O número para falar com a corretora, só dígitos: o da caixa por onde o link saiu, senão o de outra caixa de WhatsApp
  # da conta. nil quando não há nenhum.
  def self.whatsapp(account, inbox = nil)
    caixas = [inbox, *account.inboxes.where(channel_type: Carteira::MeusSeguros::Caminho::CANAIS).includes(:channel).order(:id)]
    caixas.compact.lazy.filter_map { |caixa| numero(caixa) }.first
  end

  def self.numero(inbox)
    canal = inbox.channel
    do_canal = canal.is_a?(Channel::Whatsapp) || canal.try(:medium).to_s == 'whatsapp'
    telefone = do_canal ? canal.phone_number : Waha::NumeroDoCelular.de(canal)
    telefone.to_s.delete(DIGITOS).presence
  end
  private_class_method :numero

  private

  def identidade = @identidade ||= Crm::BookingV2::BrandIdentity.new(@account)

  def kit
    return @kit if defined?(@kit)

    @kit = BrandKit.live.find_by(account_id: @account.id, is_default: true)
  end

  def logo = identidade.logo.attached? ? identidade.logo : kit&.logo

  def endereco(anexo)
    rails_blob_path(anexo, only_path: true) if anexo&.attached?
  end
end
