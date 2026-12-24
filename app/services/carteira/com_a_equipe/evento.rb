# A equipe resolveu o que faltava no seguro (#4148): o evento que faz o agente voltar com a resposta que ficou devendo. A marca, gravada em
# `CHAVE` na fala, é a idempotência: cada pergunta parada tem uma volta só. O molde é o Tools::EventoDaCobertura.
class Carteira::ComAEquipe::Evento
  CHAVE = 'autonomia_evento_do_seguro_resolvido'.freeze
  TIPO = 'seguro_resolvido'.freeze
  AVISO = 'AVISO DO SISTEMA SOBRE O SEGURO DESTE CLIENTE. Isto não é mensagem da pessoa: é o sistema avisando que você já pode ' \
          'responder.'.freeze
  RESPONDER = 'O que faltava para você ver o seguro dele foi resolvido. Consulte os seguros do cliente de novo e responda agora, numa ' \
              'mensagem curta, a pergunta que ficou aberta, sem cumprimentar de novo, sem pedir CPF nem outro dado e sem falar de sistema.'.freeze
  DA_COBERTURA = 'Ele perguntou de cobertura: consulte com `cobertura` true.'.freeze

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
    return 'ja_publicado' if publicado?(conversa) || respondeu_ao_cliente?(conversa)

    'pessoa_respondeu' if Carteira::ComAEquipe.pessoa_respondeu?(conversa, @registro)
  end

  # O cliente escreveu de novo, e o agente respondeu no turno dele (Carteira::ComAEquipe::Motivo).
  def respondeu_ao_cliente?(conversa)
    Carteira::ComAEquipe.ultimo(conversa)&.metadata.to_h['passo'] == Carteira::ComAEquipe::PASSOU
  end

  # O `LIKE` é a peneira; quem decide é o atributo.
  def publicado?(conversa)
    conversa.messages.where('content_attributes::text LIKE ?', "%#{ActiveRecord::Base.sanitize_sql_like(marca)}%")
            .any? { |mensagem| mensagem.content_attributes.to_h[CHAVE].to_s == marca }
  end

  # O que o modelo recebe no lugar da mensagem do cliente.
  def nota_do_sistema
    [AVISO, RESPONDER, (DA_COBERTURA if @registro.metadata['cobertura'])].compact.join("\n")
  end
end
