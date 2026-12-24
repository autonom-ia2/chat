# A equipe resolveu o que faltava no seguro (#4148): o evento que faz o agente voltar com a resposta que ficou devendo. A marca, gravada em
# `CHAVE` na fala, é a idempotência: cada pergunta parada tem uma volta só. O molde é o Tools::EventoDaCobertura.
class Carteira::ComAEquipe::Evento
  CHAVE = 'autonomia_evento_do_seguro_resolvido'.freeze
  TIPO = 'seguro_resolvido'.freeze
  AVISO = 'AVISO DO SISTEMA SOBRE O SEGURO DESTE CLIENTE. Isto não é mensagem da pessoa: é o sistema avisando que você já pode ' \
          'responder.'.freeze
  RESPONDER = 'O que faltava para você ver o seguro dele foi resolvido. Consulte os seguros do cliente de novo e responda agora, numa ' \
              'mensagem curta, a pergunta que ficou aberta, sem cumprimentar de novo, sem pedir CPF nem outro dado e sem falar de sistema.'.freeze
  DO_ASSUNTO = {
    Carteira::Coberturas::COBERTURA => 'Ele perguntou de cobertura: consulte com `cobertura` true.',
    Carteira::Coberturas::PARCELA => 'Ele perguntou de parcela: consulte com `parcela` true.',
    Carteira::Coberturas::PDF => 'Ele pediu a apólice: consulte com `pdf` "mandar".'
  }.freeze
  # O turno do cliente que teve a resposta em mãos, enquanto a volta não sai.
  ENTREGUE = 'carteira:com_a_equipe:entregue:%<marca>s'.freeze
  FALA_DO_TURNO = Autonomia::Agents::Tools::EventoDaCobertura::FALA_DO_TURNO

  def initialize(registro)
    @registro = registro
  end

  def tipo = TIPO

  def marca = "#{TIPO}:#{@registro.metadata['origem']}"

  # A pergunta veio antes da pausa ou do bloqueio do agente: a resposta dela ainda sai.
  def pedida_em
    @pedida_em ||= Message.where(conversation_id: @registro.conversation_id).find_by(id: @registro.message_id)&.created_at || @registro.created_at
  end

  # -> o rótulo do motivo, ou nil quando a volta ainda é devida.
  def motivo_para_calar(conversa)
    return 'resolvida' if conversa.resolved?
    return 'ja_publicado' if respondeu?(conversa)

    'pessoa_respondeu' if Carteira::ComAEquipe.pessoa_respondeu?(conversa, @registro)
  end

  # O agente já respondeu, na volta ou num turno do cliente.
  def respondeu?(conversa) = publicado?(conversa) || respondida?(conversa)

  # `turno` (`Delivery#turno`), de uma mensagem nova do cliente, consultou o que faltava. Só vale como resposta se ESSE turno falou.
  def entregue!(conversa, turno)
    Redis::Alfred.set(chave_da_entrega, turno, ex: 1.day.to_i) unless respondida?(conversa)
  end

  # O `LIKE` é a peneira; quem decide é o atributo.
  def publicado?(conversa)
    conversa.messages.where('content_attributes::text LIKE ?', "%#{ActiveRecord::Base.sanitize_sql_like(marca)}%")
            .any? { |mensagem| mensagem.content_attributes.to_h[CHAVE].to_s == marca }
  end

  # O que o modelo recebe no lugar da mensagem do cliente.
  def nota_do_sistema
    [AVISO, RESPONDER, *DO_ASSUNTO.values_at(*@registro.metadata['assuntos'])].join("\n")
  end

  private

  def respondida?(conversa)
    tipo, id = Redis::Alfred.get(chave_da_entrega).to_s.split(':', 2)
    chave = FALA_DO_TURNO[tipo]
    return false if chave.nil?

    conversa.messages.outgoing.where(sender_type: 'AgentBot', private: false, created_at: pedida_em..)
            .any? { |fala| fala.content_attributes.to_h[chave].to_s == id && !fala.failed? }
  end

  def chave_da_entrega = format(ENTREGUE, marca: marca)
end
