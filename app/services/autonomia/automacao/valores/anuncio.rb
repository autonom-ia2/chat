# O anúncio de origem do card (#3474), o que `card.anuncio` lê: o nome do anúncio do formulário de anúncio da Meta
# (`metadata.meta_lead_form.ad_name`, #2702) e, sem formulário, o nome do último toque de anúncio do card: o clique que
# abriu o WhatsApp (`ad_name`, que Crm::MetaAds::TouchEnricher grava no toque da conversa). Toque que não é anúncio
# (publicação, link do site, divulgação) não conta, pela mesma regra do resto do CRM (Crm::AnuncioDeOrigem). Quem pode
# ver o anúncio é conferido por quem chama (Valores::PROTEGIDOS); aqui só se lê.
#
# Saiu de `Valores`, que segue sendo a porta dos caminhos.
module Autonomia::Automacao::Valores::Anuncio
  module_function

  # O nome do anúncio de origem do card, ou nil. O formulário vale primeiro: é o anúncio que gerou o card.
  def do_card(card)
    card.metadata.to_h.dig('meta_lead_form', 'ad_name').presence || do_ultimo_toque(card)
  end

  # O último toque de anúncio (o de `touched_at` maior; sem a data, o mais antigo) que tem o nome.
  def do_ultimo_toque(card)
    toques = toques_de(card).select { |toque| toque['ad_name'].present? && ::Crm::AnuncioDeOrigem.fonte_de_anuncio(toque) }
    toques.max_by { |toque| toque['touched_at'].to_s }&.dig('ad_name')
  end

  # Os toques das conversas do card: a lista (`campaign_touches`) e a origem (`campaign`, onde o toque antigo mora só).
  def toques_de(card)
    conversas = [*card.linked_conversations, card.primary_conversation].compact.uniq(&:id)
    conversas.flat_map { |conversa| ::Crm::AnuncioDeOrigem.toques_de(conversa.additional_attributes.to_h) }
  end
end
