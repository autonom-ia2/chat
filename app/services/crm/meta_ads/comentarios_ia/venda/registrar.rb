# Vender na conversa (#4010): o que uma resposta da atendente contou da pessoa vai para a linha da venda (Crm::MetaAdsCommentSale).
#
# - Uma linha por conversa em cada cuidado, também com dois turnos ao mesmo tempo. Refazer o turno não muda nada.
# - `avisos` diz o que a dona precisa saber agora ('wants', 'price'): só quando nasce um interesse. Quem segue dizendo que quer é o
#   mesmo interesse, e não vira outro aviso. Volta a ser novo depois de um "não", ou VOLTA depois do último.
# - A última fala manda: o "não" tira a pessoa da espera, e o "quero" de depois a põe de volta.
# - Reclamação e pedido de uma pessoa são a passagem de sempre, nunca compra.
# - O WhatsApp só entra se a própria pessoa o escreveu (ou ditou) na conversa.
#
# No log, só ids e códigos: nunca a fala nem o número.
class Crm::MetaAds::ComentariosIa::Venda::Registrar
  VENDA = Crm::MetaAdsCommentSale
  VOLTA = 24.hours
  # Quantas mensagens da pessoa são lidas para achar o número que ela deu.
  ONDE_ESTA_O_NUMERO = 20
  BRASIL = '55'.freeze

  # numero_recusado: o modelo leu um número que não vale ou que a pessoa não escreveu; a atendente confere com ela.
  Resultado = Struct.new(:sale, :avisos, :numero_recusado, keyword_init: true)

  # message: a última mensagem da pessoa, a que este turno respondeu.
  def initialize(conversation:, care:, message:)
    @conversation = conversation
    @care = care
    @message = message
  end

  # campos: { quer_comprar:, perguntou_preco_que_nao_sei:, disse_nao:, whatsapp:, melhor_horario: }. passagem: o turno passa a conversa
  # para a equipe.
  def call(campos, passagem: false)
    lido = campos.to_h.symbolize_keys
    lido[:quer_comprar] = false if passagem
    numero = numero_da_pessoa(lido[:whatsapp])
    recusado = lido[:whatsapp].present? && numero.nil?
    return Resultado.new(avisos: [], numero_recusado: recusado) unless algo_a_guardar?(lido, numero)

    sale = linha
    avisos = sale.with_lock { guardar!(sale, lido, numero) }
    Rails.logger.info("[comentarios_ia] venda sale=#{sale.id} conversation=#{@conversation.id} avisos=#{avisos.join(',')}")
    Resultado.new(sale: sale, avisos: avisos, numero_recusado: recusado)
  end

  # A oferta saiu de verdade. Quem entrega a resposta chama depois do último pedaço.
  def ofereceu!
    linha.update!(offered_at: Time.current)
  end

  private

  def algo_a_guardar?(lido, numero)
    numero.present? || lido[:melhor_horario].present? || lido.values_at(:quer_comprar, :perguntou_preco_que_nao_sei, :disse_nao).any?(true)
  end

  def linha
    chave = { care_id: @care.id, conversation_id: @conversation.id }
    VENDA.find_by(chave) || VENDA.transaction(requires_new: true) { VENDA.create!(chave.merge(account_id: @conversation.account_id)) }
  rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
    # O outro turno gravou primeiro.
    VENDA.find_by(chave) || raise
  end

  def guardar!(sale, lido, numero)
    avisos = interesses!(sale, lido)
    sale.phone = numero || sale.phone
    sale.best_time = lido[:melhor_horario].to_s.strip.first(VENDA::BEST_TIME_LIMIT).presence || sale.best_time
    sale.save!
    avisos
  end

  def interesses!(sale, lido)
    quer = lido[:quer_comprar] == true
    desistiu!(sale) if lido[:disse_nao] == true && !quer
    novos = []
    novos << 'wants' if quer && interesse!(sale, :wants_at, :wants_message_id)
    novos << 'price' if lido[:perguntou_preco_que_nao_sei] == true && interesse!(sale, :price_asked_at, :price_message_id)
    novos
  end

  def desistiu!(sale)
    sale.declined_at ||= Time.current
    sale.assign_attributes(wants_at: nil, wants_message_id: nil, price_asked_at: nil, price_message_id: nil)
  end

  # true quando este interesse é novo. O que volta depois de VOLTA espera a dona de novo, e o aviso antigo não vale por ele.
  def interesse!(sale, quando, qual)
    sale.declined_at = nil
    return false if sale[qual] == @message.id || sale[quando]&.after?(VOLTA.ago)

    sale.assign_attributes(alerted_at: nil, contacted_at: nil)
    sale[quando] = Time.current
    sale[qual] = @message.id
    true
  end

  def numero_da_pessoa(bruto)
    digitos = bruto.to_s.delete('^0-9')
    return if digitos.empty?

    numero = em_e164(bruto.to_s.strip, digitos)
    numero if numero && escrito_por_ela?(digitos)
  end

  # Sem o código do país, é do Brasil. Um número de fora vale com o +.
  def em_e164(bruto, digitos)
    return valido("+#{digitos}") if bruto.start_with?('+')

    valido(digitos, :br) || (valido("+#{digitos}") if digitos.start_with?(BRASIL))
  end

  def valido(numero, pais = nil)
    lido = pais ? TelephoneNumber.parse(numero, pais) : TelephoneNumber.parse(numero)
    lido.e164_number if lido.valid?
  end

  # Dígito a dígito, contra tudo o que ela mandou: o DDD pode ter vindo numa mensagem e o resto em outra. O modelo pode ter posto o
  # código do Brasil que ela não escreveu.
  def escrito_por_ela?(digitos)
    escrito = @conversation.messages.incoming.reorder(id: :desc).limit(ONDE_ESTA_O_NUMERO)
                           .to_a.reverse.map { |mensagem| mensagem.content_for_llm.to_s.delete('^0-9') }.join
    [digitos, digitos.delete_prefix(BRASIL)].any? { |numero| escrito.include?(numero) }
  end
end
