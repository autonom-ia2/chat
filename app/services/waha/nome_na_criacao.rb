# #3330 — contato novo de caixa WAHA nunca nasce com o código interno do WhatsApp no nome. Prepend em
# ContactInboxWithContactBuilder (config/initializers/waha_nome_do_contato.rb). O conector já pôs o nome da agenda ou do
# perfil quando havia um; aqui só o nome automático (Waha::NomeAutomatico) dá lugar ao telefone formatado. Outras caixas,
# contato que já existe e nome de verdade seguem como antes.
module Waha::NomeNaCriacao
  private

  def contact_name
    return super unless inbox.channel.try(:waha_provider?)

    contato = contato_a_criar
    return super unless Waha::NomeAutomatico.automatico?(contact_attributes[:name], contato)

    Waha::NomeAutomatico.escolher(contato).nome
  end

  # Só para ler o telefone e os códigos; não é gravado.
  def contato_a_criar
    telefone = contact_attributes[:phone_number].presence || Waha::NomeAutomatico.numero_do_codigo(contact_attributes[:name])
    Contact.new(account: account, phone_number: telefone, custom_attributes: contact_attributes[:custom_attributes].to_h)
  end
end
