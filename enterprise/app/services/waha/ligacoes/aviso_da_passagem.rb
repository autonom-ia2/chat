# Os avisos da passagem da ligação (#3512) a quem participa dela, pelo ActionCable de cada pessoa
# (`voice_call.passagem`, com `tipo`):
# - chegou: o cartão toca para o colega, com quem passou e a última mensagem do cliente;
# - atendida: outro colega do resgate atendeu; falando: o colega atendeu no "falar antes";
# - passada: a ligação ficou com o colega; desfeita: a passagem não aconteceu (`motivo`).
class Waha::Ligacoes::AvisoDaPassagem
  EVENTO = 'voice_call.passagem'.freeze

  def initialize(call)
    @call = call
  end

  def chegou(passagem)
    dados = Waha::Ligacoes::Dados.de(@call).merge(
      direction: @call.direction_label, passagem_id: passagem['id'], de_nome: passagem['de_nome'], modo: passagem['modo'],
      resgate: passagem['rodada'].present?, ultima_mensagem: ultima_mensagem
    )
    transmitir(passagem['para'], dados.merge(tipo: 'chegou'))
  end

  # `account_id`: o painel só entrega à tela o evento da conta aberta (actionCable.js, isAValidEvent); sem ele, o aviso
  # chegava ao navegador e era descartado (#3599).
  def para(ids, tipo, **extra)
    transmitir(ids, { id: @call.id, call_id: @call.provider_call_id, provider: 'waha', account_id: @call.account_id,
                      tipo: tipo, **extra })
  end

  private

  def transmitir(ids, dados)
    User.where(id: Array(ids).compact).pluck(:pubsub_token).compact.each do |token|
      ActionCable.server.broadcast(token, { event: EVENTO, data: dados })
    end
  end

  # A última mensagem do cliente, para o colega saber do que se trata antes de atender. Anexo vai pelo nome.
  def ultima_mensagem
    mensagem = @call.conversation.messages.incoming.reorder(id: :desc).first
    return if mensagem.nil?

    anexo = mensagem.attachments.first
    arquivo = anexo && (anexo.file.attached? ? anexo.file.filename.to_s : anexo.file_type)
    { texto: mensagem.content.to_s.truncate(160), arquivo: arquivo }
  end
end
