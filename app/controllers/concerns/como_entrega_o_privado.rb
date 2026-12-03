# Cuidar dos comentários (#3306): como o privado chega a quem comentou, lido igual no post (SeusPostsCuidadoController) e no
# anúncio (Crm::MetaAdsCuidadoController). Só os campos que vieram: pausar, retomar e uma tela de antes não mexem neles.
#
# - `delivery`: 'direct', 'invite' ou 'followers'. `invite_text`: o convite. `path_texts`: { opening, opening_button, ask,
#   ask_button, not_yet }. `button`: { title, url }, ou nulo para tirar.
# - `file`: o `blob_id` devolvido pelo upload da conta (POST /upload), ou nulo para tirar.
module ComoEntregaOPrivado
  private

  def como_entrega
    campos = params.slice(:delivery, :invite_text, :file, :button, :path_texts).keys
    campos.to_h { |campo| [campo.to_sym, campo_da_entrega(campo)] }
  end

  # O que chegou e os strong params tiraram veio na forma errada: recusa, em vez de seguir com vazio.
  def campo_da_entrega(campo)
    valor = params[campo]
    return nulo_da_entrega(campo) if valor.nil? || valor == ''
    raise Crm::MetaAds::ComentariosIa::Painel::Error, "invalid_#{campo}" unless entrega_params.key?(campo)
    return arquivo_da_entrega(entrega_params[campo]) if campo == 'file'

    entrega_params[campo].then { |permitido| permitido.respond_to?(:to_h) ? permitido.to_h : permitido.to_s.strip }
  end

  def nulo_da_entrega(campo)
    raise Crm::MetaAds::ComentariosIa::Painel::Error, 'invalid_delivery' if campo == 'delivery'

    campo == 'path_texts' ? {} : nil
  end

  def arquivo_da_entrega(blob_id)
    ActiveStorage::Blob.find_signed(blob_id) || raise(Crm::MetaAds::ComentariosIa::Painel::Error, 'invalid_file')
  end

  def entrega_params
    @entrega_params ||= params.permit(:delivery, :invite_text, :file, button: [:title, :url],
                                                                      path_texts: [:opening, :opening_button, :ask, :ask_button, :not_yet])
  end
end
