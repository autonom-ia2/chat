# #3352: as mensagens anteriores a uma de referência, pela mesma chave da ordem da conversa: data e, no empate, número.
# A busca por número (MessageFinder) pula a mensagem gravada com a data original, que tem número novo e data antiga:
# campanha registrada depois da resposta e histórico importado.
#
# Só quem pede com `by_date` (o painel) passa por aqui. O aplicativo, o site e a API pública mandam só o número, que pode
# nem ser de uma mensagem da conversa (o aplicativo usa "número + 1" para incluir a própria), e seguem na busca de sempre.
class ConversaCanal::MensagensPorData
  POR_PAGINA = 20
  POR_INTERVALO = 1000
  CHAVE = '(messages.created_at, messages.id)'.freeze

  # `mensagens`: o que quem chama pode ver. A referência pode ser qualquer mensagem da conversa.
  def initialize(conversa, mensagens, before: nil, after: nil)
    @conversa = conversa
    @mensagens = mensagens
    @before = before
    @after = after
  end

  # nil = não há referência nesta conversa, ou o intervalo está invertido: quem chama usa a busca por número.
  def perform
    return ultimas_de(@mensagens) if @before.blank? && @after.blank?

    ate = chave_de(@before)
    return if ate.nil?
    return ultimas_de(@mensagens.where("#{CHAVE} < (?, ?)", *ate)) if @after.blank?

    desde = chave_de(@after)
    entre(desde, ate) if desde && (desde <=> ate).negative?
  end

  private

  def chave_de(id)
    @conversa.messages.where(id: id.to_i).pick(:created_at, :id)
  end

  def ultimas_de(mensagens)
    mensagens.reorder(created_at: :desc, id: :desc).limit(POR_PAGINA).reverse
  end

  def entre(desde, ate)
    @mensagens.where("#{CHAVE} >= (?, ?)", *desde).where("#{CHAVE} < (?, ?)", *ate)
              .reorder(created_at: :asc, id: :asc).limit(POR_INTERVALO)
  end
end
