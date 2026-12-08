# frozen_string_literal: true

# O que os cards da coorte viraram, sem dinheiro de gasto: propostas, propostas em aberto, em negociação (com o valor)
# e perdidos. É o "o que virou" do painel e da frase do painel sem login (#1960).
class Crm::MetaAds::Panel::CardTotals
  def initialize(cards)
    @cards = cards
  end

  def to_h
    open = @cards.select(&:open?)
    { quotes: @cards.count(&:quote?), open_quotes: @cards.count { |card| card.quote? && !card.sale? },
      open: open.size, open_value: open.sum(&:value).round(2), lost: @cards.count(&:lost?) }
  end
end
