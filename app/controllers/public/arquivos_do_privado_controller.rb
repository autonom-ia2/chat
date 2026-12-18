# Arquivo do privado (#4001): a página que o botão "Baixar o arquivo" do Cuidar dos comentários abre.
#
# O navegador de dentro do Instagram e do Messenger mostra o PDF, mas não deixa guardar. Aqui a pessoa vê o nome, baixa
# com um toque (o arquivo vai como anexo) e, se o navegador de dentro não baixar, tem o passo para abrir no navegador do
# celular. Também pode ver sem baixar.
#
# O endereço leva só o id assinado do blob, com propósito próprio: não vence (a pessoa abre dias depois), não diz de
# que conta é e não abre outro arquivo. Página leve, sem o app do painel: abre no 4G dentro do Instagram.
# rubocop:disable Rails/ApplicationController
class Public::ArquivosDoPrivadoController < ActionController::Base
  PROPOSITO = :arquivo_do_privado

  layout false
  around_action :no_idioma_da_conta

  def self.url(blob, locale)
    Rails.application.routes.url_helpers.public_arquivo_do_privado_url(blob.signed_id(purpose: PROPOSITO), lang: locale)
  end

  def show
    response.set_header('X-Robots-Tag', 'noindex, nofollow')
    @blob = ActiveStorage::Blob.find_signed(params[:signed_id], purpose: PROPOSITO)
    render :sumiu, status: :not_found unless @blob
  end

  private

  def no_idioma_da_conta(&)
    idioma = params[:lang].to_s
    I18n.with_locale(I18n.available_locales.map(&:to_s).include?(idioma) ? idioma : I18n.default_locale, &)
  end
end
# rubocop:enable Rails/ApplicationController
