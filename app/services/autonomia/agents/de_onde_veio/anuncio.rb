# O anúncio da Meta em que a pessoa clicou para abrir a conversa (#4012): WhatsApp, Messenger e Direct do Instagram. Lê o
# toque que o Ctwa::CampaignBuilder já grava em `campaign_touches`; vale o clique mais recente, por VALE_POR. Visita do
# site, link rastreado, publicação e campanha ficam fora.
#
# O texto do dono é a mensagem do privado do cuidado LIGADO daquele anúncio (Crm::MetaAdsCommentCare#message), a que já vai
# a quem comenta nele. A ficha antiga (`offer`) não entra: nenhuma tela a grava mais, e o preço dela pode ter mudado. Na
# entrega só para quem segue, a mensagem também não entra: o agente entregaria, sem conferir, o que o dono condicionou.
module Autonomia::Agents::DeOndeVeio::Anuncio
  TIPO = 'anúncio'.freeze
  VALE_POR = 24.hours
  REGRA = 'Fale do assunto do anúncio só quando couber na conversa. Se ela só cumprimentou, pergunte como pode ajudar; o ' \
          'assunto do anúncio pode ir na mesma frase, como exemplo. Nunca diga que ela veio de um anúncio nem que clicou.'.freeze

  module_function

  def origem(conversation)
    toque, quando = ultimo_clique(conversation)
    return if toque.nil? || quando < VALE_POR.ago

    ::Autonomia::Agents::DeOndeVeio::Origem.new(
      tipo: TIPO, quando: quando, regra: REGRA, titulo: toque['headline'],
      do_dono: texto_do_dono(conversation.account_id, toque['source_id'])
    )
  end

  # -> [toque, hora], ou nil. Os toques entram em ordem: no empate da hora, vale o último.
  def ultimo_clique(conversation)
    cliques = Array(conversation.additional_attributes.to_h['campaign_touches']).filter_map do |toque|
      quando = hora(toque) if toque.is_a?(Hash) && ::Crm::MetaAds::MessagingReferral::AD_CLICK_SOURCES.include?(toque['source'])
      [toque, quando] if quando
    end
    cliques.each_with_index.max_by { |(_toque, quando), posicao| [quando, posicao] }&.first
  end

  def hora(toque)
    Time.zone.parse(toque['touched_at'].to_s)
  rescue ArgumentError
    nil
  end

  def texto_do_dono(account_id, ad_id)
    return if ad_id.blank?

    care = ::Crm::MetaAdsCommentCare.on.find_by(account_id: account_id, target_kind: 'ad', target_id: ad_id.to_s)
    care.texto_do_privado if care&.no_privado? && !care.so_seguidor?
  end
end
