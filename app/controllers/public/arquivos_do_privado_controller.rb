# Links "Baixar o arquivo" que o privado mandou entre 18 e 19/12/2026 (#4001)
# apontam para /arquivo/<id>. A página de baixar saiu; o endereço continua e
# leva direto ao arquivo, como o botão "Abrir o arquivo" sempre fez.
# rubocop:disable Rails/ApplicationController
class Public::ArquivosDoPrivadoController < ActionController::Base
  def show
    blob = ActiveStorage::Blob.find_signed(params[:signed_id], purpose: :arquivo_do_privado)
    return head :not_found unless blob

    redirect_to rails_blob_url(blob)
  end
end
# rubocop:enable Rails/ApplicationController
