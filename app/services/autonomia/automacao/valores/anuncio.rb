# O último anúncio que o cliente clicou (#3474), o que `card.anuncio` lê: o mais recente entre o formulário de anúncio
# da Meta (`metadata.meta_lead_form.ad_name`, #2702, datado por `captured_at`) e os cliques de anúncio do card
# (`ad_name` do toque, datado por `touched_at`, que Crm::MetaAds::TouchEnricher grava na conversa; o clique que abriu o
# WhatsApp). Quem entrou por um anúncio e depois clicou em outro vale o segundo; o formulário não ganha só por existir.
# Sem data, conta como o mais antigo (o toque legado); empatando, vale o formulário. Toque que não é anúncio
# (publicação, link do site, divulgação) não conta, pela mesma regra do resto do CRM (Crm::AnuncioDeOrigem). Quem pode ver
# o anúncio é conferido por quem chama (Valores::PROTEGIDOS); aqui só se lê.
#
# Saiu de `Valores`, que segue sendo a porta dos caminhos.
module Autonomia::Automacao::Valores::Anuncio
  module_function

  # O nome do último anúncio clicado pelo cliente, ou nil.
  def do_card(card)
    candidatos = [*do_formulario(card), *dos_toques(card)]
    candidatos.each_with_index.max_by { |(_nome, quando), posicao| [quando.to_s, -posicao] }&.first&.first
  end

  # [[nome, data]] do formulário de anúncio, ou nada.
  def do_formulario(card)
    formulario = card.metadata.to_h['meta_lead_form'].to_h
    [[formulario['ad_name'], formulario['captured_at']]] if formulario['ad_name'].present?
  end

  # [[nome, data]] dos toques de anúncio que têm o nome.
  def dos_toques(card)
    toques = toques_de(card).select { |toque| toque['ad_name'].present? && ::Crm::AnuncioDeOrigem.fonte_de_anuncio(toque) }
    toques.map { |toque| [toque['ad_name'], toque['touched_at']] }
  end

  # Os toques das conversas do card: a lista (`campaign_touches`) e a origem (`campaign`, onde o toque antigo mora só).
  def toques_de(card)
    conversas = [*card.linked_conversations, card.primary_conversation].compact.uniq(&:id)
    conversas.flat_map { |conversa| ::Crm::AnuncioDeOrigem.toques_de(conversa.additional_attributes.to_h) }
  end
end
