# O telefone que estava na ficha enquanto ela tinha um canal em que a própria pessoa diz quem é: o site, o e-mail e a API pública
# (#4066). Pode ter sido ela que o pôs ali, e por isso ele sozinho não basta para o agente mostrar os seguros: ele pede o CPF
# (Carteira::FichaDoNumero).
#
# Enquanto o canal existe, basta olhar para ele. Quando ele sai da ficha (a caixa foi apagada, ou a limpeza dos vínculos parados),
# o telefone daquele momento fica guardado nela. Vale só para esse número: trocado o telefone, deixa de valer sozinho. É um objeto,
# { número => true }: quando duas fichas são juntadas (ContactMergeAction), os números das duas ficam.
module Carteira::TelefoneDeclarado
  CHAVE = 'telefones_declarados'.freeze
  CANAIS = %w[Channel::WebWidget Channel::Email].freeze
  # Numa instrução só, no banco: não é mudança da ficha, e não pode passar por cima do que outro grava nela agora.
  MARCAR = "additional_attributes = COALESCE(additional_attributes, '{}'::jsonb) || jsonb_build_object('#{CHAVE}', " \
           "CASE jsonb_typeof(additional_attributes -> '#{CHAVE}') WHEN 'object' THEN additional_attributes -> '#{CHAVE}' " \
           "ELSE '{}'::jsonb END || jsonb_build_object(phone_number, true))".freeze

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
           .update_all(MARCAR) # rubocop:disable Rails/SkipsModelValidations
  end

  # A marca é lida do banco, e depois de olhar os canais: a ficha pode ter sido carregada antes de o canal sair.
  def vale?(contato)
    declarados = dos_atributos(Contact.where(id: contato.id).pick(:additional_attributes)).keys
    declarados.any? { |numero| Crm::BookingV2::PhoneLookup.candidates(numero).include?(contato.phone_number) }
  end

  # Antes de gravar os atributos da ficha (ContactCarteira): quem a carregou antes de o canal sair não tem a marca, e gravaria sem
  # ela. Com a linha travada, como o próprio UPDATE faria em seguida.
  def preservar(contato)
    guardados = Contact.where(id: contato.id).lock.pick(:additional_attributes) if contato.persisted?
    atributos = Carteira::NumeroDaConversa.manter_troca(contato.additional_attributes.to_h, guardados.to_h)
    declarados = dos_atributos(guardados).merge(dos_atributos(atributos))
    contato.additional_attributes = declarados.empty? ? atributos.except(CHAVE) : atributos.merge(CHAVE => declarados)
  end

  # Só o objeto que este módulo grava: o site e a API aceitam qualquer valor nos atributos da ficha.
  def dos_atributos(atributos)
    declarados = atributos.to_h[CHAVE]
    declarados.is_a?(Hash) ? declarados : {}
  end
end
