# O telefone que estava na ficha enquanto ela tinha um canal em que a própria pessoa diz quem é: o site, o e-mail e a API pública
# (#4066). Pode ter sido ela que o pôs ali, e por isso ele sozinho não basta para o agente mostrar os seguros: ele pede o CPF
# (Carteira::FichaDoNumero).
#
# Enquanto o canal existe, basta olhar para ele. Quando ele sai da ficha (a caixa foi apagada, ou a limpeza dos vínculos parados),
# o telefone daquele momento fica guardado nela. Vale só para esse número: trocado o telefone, deixa de valer sozinho.
module Carteira::TelefoneDeclarado
  CHAVE = 'telefone_declarado'.freeze
  CANAIS = %w[Channel::WebWidget Channel::Email].freeze
  # Numa instrução só, no banco: não é mudança da ficha, e não pode passar por cima do que outro grava nela agora.
  MARCAR = "additional_attributes = COALESCE(additional_attributes, '{}'::jsonb) || jsonb_build_object(?, phone_number)".freeze

  module_function

  # O WhatsApp por QR Code também é um canal de API, e lá o número é de quem escreve.
  def canal?(inbox)
    CANAIS.include?(inbox.channel_type) || (inbox.channel.is_a?(Channel::Api) && !inbox.channel.waha_provider?)
  end

  # Os vínculos (relation) que vão sair da ficha.
  def guardar(vinculos)
    caixas = Inbox.where(id: vinculos.reselect(:inbox_id)).includes(:channel).select { |inbox| canal?(inbox) }
    return if caixas.empty?

    Contact.where(id: vinculos.where(inbox_id: caixas).reselect(:contact_id)).where.not(phone_number: [nil, ''])
           .update_all([MARCAR, CHAVE]) # rubocop:disable Rails/SkipsModelValidations
  end

  def vale?(contato)
    declarado = contato.additional_attributes.to_h[CHAVE]
    declarado.present? && Crm::BookingV2::PhoneLookup.candidates(declarado).include?(contato.phone_number)
  end
end
