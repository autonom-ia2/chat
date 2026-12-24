# A equipe resolveu o que faltava no seguro (#4148): o evento que faz o agente voltar com a resposta que ficou devendo. A marca, gravada em
# `CHAVE` na fala, é a idempotência: cada pergunta parada tem uma volta só. O molde é o Tools::EventoDaCobertura.
class Carteira::ComAEquipe::Evento
  CHAVE = 'autonomia_evento_do_seguro_resolvido'.freeze
  TIPO = 'seguro_resolvido'.freeze
  # Na fala que deixou uma parte para a equipe.
  EM_PARTE = 'autonomia_falta_a_equipe'.freeze
  AVISO = 'AVISO DO SISTEMA SOBRE O SEGURO DESTE CLIENTE. Isto não é mensagem da pessoa: é o sistema avisando que você já pode ' \
          'responder.'.freeze
  RESPONDER = 'O que faltava para você ver o seguro dele foi resolvido. Consulte os seguros do cliente de novo e responda agora, numa ' \
              'mensagem curta, a pergunta que ficou aberta, sem cumprimentar de novo, sem pedir CPF nem outro dado e sem falar de sistema.'.freeze
  DO_ASSUNTO = {
    Carteira::Coberturas::COBERTURA => 'Ele perguntou de cobertura: consulte com `cobertura` true.',
    Carteira::Coberturas::PARCELA => 'Ele perguntou de parcela: consulte com `parcela` true.',
    Carteira::Coberturas::PDF => 'Ele pediu a apólice: consulte com `pdf` "mandar".',
    Carteira::Coberturas::TEXTO => 'A resposta dele está no texto da apólice: consulte com a pergunta dele em `procurar`.'
  }.freeze
  # Resolvido depois das 24 horas: a volta espera o cliente escrever.
  RETOMADA = 'Ele acabou de escrever de novo. Se a última mensagem dele trouxer outro pedido, responda junto.'.freeze
  # O turno do cliente que teve a resposta em mãos, enquanto a volta não sai.
  ENTREGUE = 'carteira:com_a_equipe:entregue:%<marca>s'.freeze
  FALA_DO_TURNO = Autonomia::Agents::Tools::EventoDaCobertura::FALA_DO_TURNO

  def initialize(registro)
    @registro = registro
  end

  def tipo = TIPO

  # Resolvido depois das 24 horas: a volta é também a resposta da mensagem com que o cliente voltou.
  def retomada? = @registro.metadata['retomada'] == true

  def marca = "#{TIPO}:#{@registro.metadata['origem']}"

  # A pergunta veio antes da pausa ou do bloqueio do agente: a resposta dela ainda sai.
  def pedida_em = parada&.created_at || @registro.created_at

  # A mensagem que ficou sem resposta.
  def mensagem_id = Carteira::ComAEquipe::Pergunta.new(@registro).mensagem&.id

  attr_reader :registro

  # -> o rótulo do motivo, ou nil quando a volta ainda é devida.
  def motivo_para_calar(conversa)
    return 'resolvida' if conversa.resolved?
    return 'ja_publicado' if respondeu?(conversa)
    return 'outro_numero' if Carteira::ComAEquipe.outro_numero?(conversa, @registro)

    'pessoa_respondeu' if Carteira::ComAEquipe.pessoa_respondeu?(conversa, @registro)
  end

  # O agente já respondeu, na volta ou num turno do cliente.
  def respondeu?(conversa) = publicado?(conversa) || respondida?(conversa)

  # `turno` (`Delivery#turno`), de uma mensagem nova do cliente, consultou o que faltava. Só vale como resposta se ESSE turno falou.
  def entregue!(conversa, turno)
    Redis::Alfred.set(chave_da_entrega, turno, ex: 1.day.to_i) unless respondida?(conversa)
  end

  # Esta mensagem é a resposta, da volta ou do turno do cliente que a deu.
  def resposta?(mensagem)
    return true if mensagem.id == a_que_falhou

    atributos = mensagem.content_attributes.to_h
    chave, id = turno_que_respondeu
    atributos[CHAVE].to_s == marca || (chave.present? && atributos[chave].to_s == id)
  end

  # A que falhou no envio não chegou ao cliente. O reenvio pela conversa apaga a marca dela: o registro guarda qual é (Andar#nao_saiu).
  # O `LIKE` é a peneira; quem decide é o atributo.
  def publicado?(conversa)
    return true if a_que_falhou && conversa.messages.where(id: a_que_falhou).where.not(status: :failed).exists?

    da_volta(conversa).any? { |mensagem| !mensagem.failed? }
  end

  # A fala da volta saiu e disse que a equipe completa.
  def em_parte?(conversa) = da_volta(conversa).any? { |mensagem| mensagem.content_attributes.to_h[EM_PARTE] && !mensagem.failed? }

  # A orientação do turno: só o modelo lê, fora da fala do cliente (`Operate::VoltaDoSeguro`).
  def nota_do_sistema
    [AVISO, RESPONDER, *DO_ASSUNTO.values_at(*@registro.metadata['assuntos']), (RETOMADA if retomada?)].compact.join("\n")
  end

  private

  def da_volta(conversa)
    conversa.messages.where('content_attributes::text LIKE ?', "%#{ActiveRecord::Base.sanitize_sql_like(marca)}%")
            .select { |mensagem| mensagem.content_attributes.to_h[CHAVE].to_s == marca }
  end

  def parada
    @parada ||= Message.where(conversation_id: @registro.conversation_id).find_by(id: @registro.message_id)
  end

  def a_que_falhou = @registro.metadata['fala']

  def respondida?(conversa)
    chave, id = turno_que_respondeu
    return false if chave.nil?

    conversa.messages.outgoing.where(sender_type: 'AgentBot', private: false, created_at: pedida_em..)
            .any? { |fala| fala.content_attributes.to_h[chave].to_s == id && !fala.failed? }
  end

  # -> [o atributo da fala, o id], ou nil.
  def turno_que_respondeu
    tipo, id = Redis::Alfred.get(chave_da_entrega).to_s.split(':', 2)
    [FALA_DO_TURNO[tipo], id] if FALA_DO_TURNO.key?(tipo)
  end

  def chave_da_entrega = format(ENTREGUE, marca: marca)
end
