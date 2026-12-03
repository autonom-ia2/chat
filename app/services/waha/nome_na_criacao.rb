# #3330 — contato novo de caixa WAHA nunca nasce com o código interno do WhatsApp no nome. Prepend em
# ContactInboxWithContactBuilder (config/initializers/waha_nome_do_contato.rb). O conector já pôs o nome da agenda ou do
# perfil quando havia um; aqui só o nome automático (Waha::NomeAutomatico) dá lugar ao telefone formatado. O contato que já
# existe e volta por esta caixa passa pela mesma regra: só o nome automático é trocado. Outras caixas e nome de verdade
# seguem como antes.
module Waha::NomeNaCriacao
  private

  def find_contact
    contato = super
    trocar_nome_automatico(contato) if contato && caixa_waha?
    contato
  end

  # Conferido de novo com o contato travado: o nome que uma pessoa acabou de escrever fica. Contato antigo com outro campo
  # inválido não grava e fica com o nome que tinha: a conversa tem de ser criada assim mesmo.
  def trocar_nome_automatico(contato)
    return unless Waha::NomeAutomatico.automatico?(contato.name, contato)

    contato.with_lock do
      next unless Waha::NomeAutomatico.automatico?(contato.name, contato)

      nome = Waha::NomeAutomatico.escolher(contato, perfil: contact_attributes[:name]).nome
      contato.restore_attributes unless contato.update(name: nome)
    end
  end

  def caixa_waha?
    inbox.channel.try(:waha_provider?)
  end

  def contact_name
    return super unless caixa_waha?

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
