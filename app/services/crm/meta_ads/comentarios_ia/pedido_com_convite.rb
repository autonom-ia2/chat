# IA cuida dos comentários (#4039): o que muda no pedido do Classificador quando a legenda convida a comentar para receber algo. Atender ao
# convite é pedir aquilo, mesmo com uma palavra só: sem isto, "TIME" num post que diz "Comente TIME e receba o e-book" era lido como um nome ou
# um elogio.
#
# Quem diz se a legenda convida é a IA, numa pergunta à parte (ConviteDaLegenda). Sem convite, nada daqui entra: com estes textos, a IA errava
# mais nos posts sem convite. Na dúvida, entram: a falta deles perde o pedido (docs/audit/2026-12-22-pedido-sem-resposta-4039.md).
module Crm::MetaAds::ComentariosIa::PedidoComConvite
  CLASSIFICADOR = Crm::MetaAds::ComentariosIa::Classificador
  CONVITE = 'When the caption invites people to comment in order to receive something, a comment that takes up the invitation asks for ' \
            'that thing, just like one that asks for it in a full sentence. It can be a single word, misspelled, or come with a name, a ' \
            'greeting, an emoji or a tagged friend. A comment that only praises, reacts or calls a friend does not take it up. Taking up ' \
            'the invitation is never no_reply. When the caption makes no such invitation, nothing in this paragraph applies: decide only ' \
            'by the decisions below.'.freeze
  # Com o "para quem", o convite vai dentro de `private`, depois de como ler o critério. Num parágrafo antes das decisões, a IA passava a ler o
  # critério palavra por palavra, e quem perguntava o preço para revender ficava sem resposta (o mesmo audit).
  NO_CRITERIO = 'When the caption invites people to comment in order to receive something, taking up the invitation is asking for ' \
                'that thing: it can be a single word, misspelled, or come with a name, a greeting, an emoji or a tagged friend. ' \
                'Praise, a reaction or just calling a friend does not take it up.'.freeze
  # A IA que só responde no comentário não tem como entregar o que o post prometeu mandar.
  SO_NO_COMENTARIO = {
    CLASSIFICADOR::PEDIU_O_MATERIAL =>
      'The post offers to send something to people (a file, a link, a list, access to something) and the person asks ' \
      'for it. A comment cannot deliver it, so the owner sends it. This is a request, never a complaint.',
    CLASSIFICADOR::NO_COMENTARIO => "#{CLASSIFICADOR::PERGUNTA}, but it is not material_request. It is answered in the comment itself."
  }.freeze
  # Atender ao convite continua sendo `private` (o Cuidar o deixa com o dono, sem o que mandar): proibido aqui, só sobrava virar reclamação.
  SEM_PRODUTO = 'This post does not offer a product: never choose private or price, except for a comment that takes up an invitation ' \
                'in the caption, which is private.'.freeze

  module_function

  # O parágrafo antes das decisões. Com o critério do dono, o convite está em `private`.
  def paragrafo(criterio)
    criterio ? '' : "#{CONVITE}\n"
  end

  # A lista do Classificador, com o convite. Sem `private` nela, o cuidado só responde no comentário.
  def decisoes(lista, criterio)
    return lista.merge('private' => "#{lista['private']} #{NO_CRITERIO}") if criterio
    return lista if lista.key?('private')

    lista.except(CLASSIFICADOR::NO_COMENTARIO).merge(SO_NO_COMENTARIO)
  end
end
