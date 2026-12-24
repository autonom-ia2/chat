# Vender na conversa (#4010): como a pessoa quer ser avisada quando alguém quer comprar no Direct. Cada pessoa vê e muda só os avisos
# dela, com qualquer função: quem recebe é decidido na hora do aviso (Venda::QuemRecebe). Só com a chave da conta.
#
# GET avisos_da_venda → { wants, price, direct_stopped, phone, no_phone, whatsapp, device }. `whatsapp`: há de onde mandar agora. Falso esconde
#     o WhatsApp da tela. `device`: algum celular ou navegador da pessoa já recebe aviso.
# PUT avisos_da_venda   wants, price, direct_stopped, phone (E.164, ou vazio para tirar), no_phone → o mesmo. As chaves ausentes ficam.
#     422 { error: 'invalid_phone' | 'company_number' | 'invalid' }. `company_number`: o número é de uma caixa da própria empresa.
class Api::V1::Accounts::AvisosDaVendaController < Api::V1::Accounts::BaseController
  AVISOS = [:wants, :price, :direct_stopped].freeze

  before_action :ensure_venda

  def show
    render json: payload(meus_avisos)
  end

  def update
    return render_unprocessable('invalid') unless tipos_certos?
    return render_unprocessable('company_number') if telefone_da_empresa?

    avisos = Current.account_user.with_lock { meus_avisos.tap { |meus| meus.update(mudancas) } }
    return render_unprocessable(avisos.errors.include?(:phone) ? 'invalid_phone' : 'invalid') if avisos.errors.any?

    Crm::MetaAds::ComentariosIa::Venda::ModeloDoWhatsappJob.perform_later(Current.account.id) if avisos.saved_change_to_phone? && avisos.phone
    render json: payload(avisos)
  end

  private

  def ensure_venda
    head :not_found unless Current.account.feature_enabled?(Crm::MetaAds::ComentariosIa::Venda::FLAG)
  end

  def meus_avisos
    Crm::MetaAdsSaleAlert.da_pessoa(account_id: Current.account.id, user_id: Current.user.id)
  end

  def payload(avisos)
    { wants: avisos.wants, price: avisos.price, direct_stopped: avisos.direct_stopped, phone: avisos.phone,
      no_phone: avisos.no_phone_at.present?, whatsapp: numeros.algum_no_ar?,
      device: Crm::MetaAds::ComentariosIa::Venda::QuemRecebe.aparelho?(Current.user) }
  end

  def avisos_params
    @avisos_params ||= params.permit(*AVISOS, :phone, :no_phone)
  end

  # Um valor de outro tipo viraria "sim", ou apagaria o número, sem ninguém pedir.
  def tipos_certos?
    chaves = params.slice(*AVISOS, :no_phone).values
    chaves.all? { |valor| [true, false].include?(valor) } && (params[:phone].nil? || params[:phone].is_a?(String))
  end

  # Quem deixa um número deixa de estar "sem outro número", e quem diz que não tem fica sem ele.
  def mudancas
    novo = avisos_params.slice(*AVISOS).to_h
    return novo.merge(phone: nil, no_phone_at: Time.current) if avisos_params[:no_phone]

    novo[:no_phone_at] = nil if avisos_params.key?(:no_phone) || avisos_params.key?(:phone)
    novo[:phone] = avisos_params[:phone].presence if avisos_params.key?(:phone)
    novo
  end

  def telefone_da_empresa?
    phone = avisos_params[:phone]
    phone.present? && numeros.da_empresa?(phone)
  end

  def numeros
    @numeros ||= Crm::AvisoNoWhatsapp::Numeros.new(Current.account)
  end

  def render_unprocessable(error)
    render json: { error: error }, status: :unprocessable_entity
  end
end
