# Quem é a pessoa para a conta (#4009): a leitura única que decide como falar com ela. Só lê o que está gravado; nunca vai à
# Meta.
#
#   ficha = Contacts::Ficha.de(contact, inbox: conversation.inbox)
#   ficha.tipo            :proxima, :cliente ou :demais. As marcas convivem: quem é próximo e cliente é :proxima.
#   ficha.proxima?        a conta marcou "Pessoa próxima". Sempre false com a flag `agente_sabe_quem_fala` desligada
#                         (Crm::Relacao.proxima_ligada?), mesmo com a marca gravada.
#   ficha.cliente?        a marca "Cliente" do contato
#   ficha.cliente_desde   Time ou nil
#   ficha.segue_a_conta   a pessoa segue o perfil da caixa: true, false ou nil (não se sabe)
#   ficha.conta_segue     o perfil da caixa segue a pessoa: true, false ou nil (não se sabe)
#   ficha.seguidores      Integer ou nil
#   ficha.verificado      true, false ou nil
#   ficha.lida_em         quando a Meta respondeu pela última vez: Time ou nil
#
# nil não é não: sem saber, ninguém afirma que a pessoa não segue. `inbox` diz de qual perfil se fala: o que depende da caixa
# (segue_a_conta e conta_segue) só vale se a última leitura foi feita por ela. Lido por outra, ou antes de a leitura guardar a
# caixa, volta nil até a próxima mensagem da pessoa. Sem contato, tudo é "não se sabe".
# Serve para o tom da conversa: nunca é citada à pessoa nem decide o que ela recebe.
Contacts::Ficha = Data.define(:proxima, :cliente, :cliente_desde, :segue_a_conta, :conta_segue, :seguidores, :verificado, :lida_em) do
  # O contato de quem tem este id na caixa: no comentário do Instagram, o `from.id` que a Meta manda (Conversa.criar! usa o
  # mesmo). A CONFERIR numa caixa real se ele é igual ao id do Direct: se não for, o contato não é achado aqui, e a pessoa é
  # tratada como desconhecida, nunca como outra.
  def self.contato_da_caixa(inbox, source_id)
    inbox.contact_inboxes.find_by(source_id: source_id.to_s)&.contact if inbox && source_id.present?
  end

  def self.de(contact, inbox: nil)
    contact ||= Contact.new
    dados = contact.additional_attributes.to_h
    leitura = dados[Instagram::PerfilDaPessoa::LEITURA].to_h
    da_caixa = inbox.nil? || leitura['inbox_id'] == inbox.id

    new(proxima: contact.relacao_proxima? && Crm::Relacao.proxima_ligada?(contact.account),
        cliente: contact.customer?, cliente_desde: contact.customer_since,
        segue_a_conta: (dados['social_instagram_is_user_follow_business'] if da_caixa),
        conta_segue: (dados['social_instagram_is_business_follow_user'] if da_caixa),
        seguidores: dados['social_instagram_follower_count'], verificado: dados['social_instagram_is_verified_user'],
        lida_em: (Time.zone.at(leitura['at'].to_i) if leitura['at']))
  end

  def tipo
    return :proxima if proxima
    return :cliente if cliente

    :demais
  end

  def proxima? = proxima
  def cliente? = cliente
end
