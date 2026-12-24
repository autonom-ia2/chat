# Vender na conversa (#4010): o que uma resposta da atendente contou da pessoa vai para a linha da venda (Crm::MetaAdsCommentSale).
#
# - Uma linha por conversa em cada cuidado, também com dois turnos ao mesmo tempo. Refazer o turno não muda nada.
# - `avisos` diz o que a dona precisa saber agora ('wants', 'price'): só quando nasce um interesse. Quem segue dizendo que quer é o
#   mesmo interesse, e não vira outro aviso. Volta a ser novo depois de um "não", ou VOLTA depois do último.
# - A última fala manda: o "não" tira a pessoa da espera, e o "quero" de depois a põe de volta. Vale a ordem das mensagens, não a dos
#   turnos: `declined_at` é a hora da mensagem do "não".
# - Reclamação e pedido de uma pessoa não são compra, e quem separa é o modelo (`quer_comprar`). O sinal de passagem no mesmo turno não
#   apaga a compra: perder um comprador em silêncio é pior que um aviso a mais. O que fazer com o sinal é do Operate::NaVenda.
# - O WhatsApp só entra se a própria pessoa o escreveu (ou ditou) na conversa.
#
# No log, só ids e códigos: nunca a fala nem o número.
class Crm::MetaAds::ComentariosIa::Venda::Registrar
  VENDA = Crm::MetaAdsCommentSale
  PEDACOS = Crm::MetaAds::ComentariosIa::Pedacos
  VOLTA = 24.hours
  # Quantas mensagens da pessoa são lidas para achar o número que ela deu.
  ONDE_ESTA_O_NUMERO = 20
  BRASIL = '55'.freeze
  # Cada interesse: quando, e em qual mensagem.
  INTERESSES = [%i[wants_at wants_message_id], %i[price_asked_at price_message_id]].freeze

  # numero_recusado: o modelo leu um número que não vale ou que a pessoa não escreveu; a atendente confere com ela.
  Resultado = Struct.new(:sale, :avisos, :numero_recusado, keyword_init: true)

  # message: a última mensagem da pessoa, a que este turno respondeu.
  def initialize(conversation:, care:, message:)
    @conversation = conversation
    @care = care
    @message = message
  end

  # campos: { quer_comprar:, perguntou_preco_que_nao_sei:, disse_nao:, whatsapp:, melhor_horario: }
  def call(campos)
    lido = campos.to_h.symbolize_keys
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
    { phone: numero, best_time: lido[:melhor_horario].to_s.strip.first(VENDA::BEST_TIME_LIMIT).presence }.each do |campo, novo|
      sale[campo] = novo if novo && mais_nova?(sale, campo)
    end
    sale.save!
    avisos
  end

  # De qual mensagem veio o telefone, o horário ou o "não": um turno refeito ou atrasado não desfaz o que ela disse depois. Fica no cache, só
  # pelo tempo em que dois turnos podem se cruzar, e dentro da trava da linha. Sem ele, vale o último turno.
  def mais_nova?(sale, campo)
    return false if veio_de(sale, campo) > @message.id

    Rails.cache.write(chave(sale, campo), @message.id, expires_in: VOLTA)
    true
  end

  def veio_de(sale, campo) = Rails.cache.read(chave(sale, campo)).to_i
  def chave(sale, campo) = "comentarios_ia/venda/#{sale.id}/#{campo}"

  def interesses!(sale, lido)
    quer = lido[:quer_comprar] == true
    desistiu!(sale) if lido[:disse_nao] == true && !quer
    novos = []
    novos << 'wants' if quer && interesse!(sale, :wants_at, :wants_message_id)
    novos << 'price' if lido[:perguntou_preco_que_nao_sei] == true && interesse!(sale, :price_asked_at, :price_message_id)
    novos
  end

  def desistiu!(sale)
    return if sale.declined_at&.>=(hora) || !mais_nova?(sale, :nao)

    depois, antes = INTERESSES.partition { |_quando, qual| sale[qual].to_i > @message.id }
    antes.flatten.each { |campo| sale[campo] = nil }
    sale.declined_at = hora if depois.empty?
  end

  # true quando este interesse é novo. O que volta depois de VOLTA espera a dona de novo, e o aviso antigo não vale por ele.
  def interesse!(sale, quando, qual)
    return false if passou?(sale, qual)

    sale.declined_at = nil if sale.declined_at&.before?(hora)
    # A mensagem é sempre a última: é por ela que se sabe o que veio depois do quê.
    sale[qual] = @message.id
    return false if sale[quando]&.after?(VOLTA.ago)

    sale.assign_attributes(alerted_at: nil, contacted_at: nil)
    sale[quando] = Time.current
    true
  end

  # Um turno refeito: a pessoa já disse outra coisa depois desta mensagem, ou esta já foi guardada.
  def passou?(sale, qual)
    sale.declined_at&.after?(hora) || sale[qual].to_i >= @message.id || veio_de(sale, :nao) > @message.id
  end

  # Na precisão do banco.
  def hora
    @message.created_at.floor(6)
  end

  def numero_da_pessoa(bruto)
    digitos = bruto.to_s.delete('^0-9')
    return if digitos.empty?

    numero = em_e164(bruto.to_s.strip, digitos)
    numero if numero && escrito_por_ela?(numero)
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

  # Dígito a dígito, contra os números que ela mandou: o telefone pode vir partido ("11 98765 4321"), até em duas mensagens seguidas, mas
  # nunca do meio de outro número nem de números com palavras entre eles ("quero 11 unidades"). O DDD tem de ser dela; o código do
  # Brasil, não.
  def escrito_por_ela?(numero)
    formas = formas_de(numero)
    numeros_dela.any? { |seguidos| seguidos.each_index.any? { |inicio| comeca_em?(seguidos, inicio, formas) } }
  end

  def comeca_em?(seguidos, inicio, formas)
    junto = +''
    seguidos[inicio..].each do |digitos|
      junto << digitos
      return true if formas.include?(junto)
      return false if junto.length > formas.map(&:length).max
    end
    false
  end

  def formas_de(numero)
    digitos = numero.delete('+')
    formas = [digitos, "00#{digitos}"]
    return formas unless digitos.start_with?(BRASIL)

    formas + [digitos.delete_prefix(BRASIL), "0#{digitos.delete_prefix(BRASIL)}"]
  end

  # Os grupos de números sem letra no meio: "WhatsApp:11 98765-4321" é um grupo só.
  def numeros_dela
    falas = @conversation.messages.incoming.reorder(id: :desc).limit(ONDE_ESTA_O_NUMERO).to_a.reverse
    escrito = falas.map { |mensagem| mensagem.content_for_llm.to_s }.join("\n")
    escrito.each_char.slice_when { |um, outro| PEDACOS.letra?(um) != PEDACOS.letra?(outro) }
           .map { |seguidos| seguidos.map { |letra| PEDACOS.digito?(letra) ? letra : ' ' }.join.split }
  end
end
