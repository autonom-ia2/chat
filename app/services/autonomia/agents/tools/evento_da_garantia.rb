# O LEMBRETE DE VENCIMENTO DO SEGURO GARANTIA (#3991): o evento que faz o agente falar sem o cliente ter escrito, no molde do aviso de
# pagamento do Seguro Viagem (`Tools::EventoDaViagem`). Nasce da emissão (`EmissaoDeGarantia`) e da data em que ela vence: a garantia
# que ganha outra data é outro evento.
#
# A MARCA (`marca`, gravada em `CHAVE` na fala) é a idempotência: a nova tentativa acha a mensagem e não fala de novo. É também o `turno`
# do contexto de entrega (`Delivery#marca_do_evento`).
#
# OS FATOS vão ao MODELO, que escreve o lembrete na voz dele: qual garantia e até quando vale. Nunca CPF, nome nem valor.
class Autonomia::Agents::Tools::EventoDaGarantia
  CHAVE = 'autonomia_evento_da_garantia'.freeze
  TIPO = 'lembrete_de_vencimento'.freeze

  attr_reader :emissao

  # `garantia`: "do contrato 45/2026"; `data`: o último dia, como o cliente lê.
  def initialize(emissao:, garantia:, data:)
    @emissao = emissao
    @garantia = garantia
    @data = data
  end

  def tipo
    TIPO
  end

  def marca
    "garantia:#{emissao.id}:#{emissao.vence_em&.iso8601}:#{TIPO}"
  end

  # -> a mensagem da conversa que já carrega a marca, ou nil. O `LIKE` é a peneira; quem decide é o atributo.
  def mensagem(conversa)
    return nil if conversa.blank?

    conversa.messages.where('content_attributes::text LIKE ?', "%#{ActiveRecord::Base.sanitize_sql_like(marca)}%")
            .detect { |message| message.content_attributes.to_h[CHAVE].to_s == marca }
  end

  def publicado?(conversa)
    mensagem(conversa).present?
  end

  # O que o modelo recebe no lugar da mensagem do cliente.
  def nota_do_sistema
    [
      'AVISO DO SISTEMA SOBRE O VENCIMENTO DE UM SEGURO GARANTIA EMITIDO NESTA CONVERSA. Isto não é mensagem da pessoa: é o ' \
      'sistema pedindo que você fale com ela agora, na sua voz. É um lembrete; ela não pediu nada agora.',
      "Fatos: o seguro garantia #{@garantia} vale até #{@data}.",
      'Em uma mensagem curta, diga qual garantia é e até quando vale, e pergunte se o contrato foi prorrogado ou mudou, como ' \
      'valor, prazo ou aditivo. Neste turno não cote nem emita.'
    ].join("\n")
  end
end
