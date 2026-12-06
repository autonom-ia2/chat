# A conexão da caixa na tela do membro que reconecta (#3326), nos mesmos termos da tela de quem gerencia.
# - A caixa só aparece conectada com o conector ligado.
# - O QR Code só aparece com o conector desligado e um pedido de membro em andamento. O de quem gerencia nunca vem aqui: com ele em
#   andamento, a tela diz que essa pessoa já está conectando (#3407 E14).
class Waha::Conexoes::Situacao
  Pedido = Waha::Conexoes::Pedido
  Reconexao = Waha::Conexoes::Reconexao

  def initialize(inbox, client: Waha::Client.new)
    @inbox = inbox
    @client = client
    @pedido = Pedido.new(inbox.id)
    @sessao = inbox.channel.additional_attributes.to_h['session'].to_s
  end

  def json
    @atual = @pedido.atual.to_h
    estado = estado_para_a_tela(Waha::Conexoes::SemResposta.estado(@client, @sessao)['status'])
    # Conectou: a faixa some na hora, sem esperar a rotina.
    Waha::Conexao.aberta_da(@inbox).conectada! if estado == 'connected'
    resposta(estado, codigo: (qr if estado == 'awaiting_scan'), errado: estado != 'connected' && @pedido.numero_errado?)
      .merge(quem_conecta(estado)).merge(motivo(estado))
  rescue Waha::Client::NotFound
    # A sessão não existe mais no motor (#3407): a caixa está desconectada, e o botão a refaz (Waha::Conexoes::Reconexao#pedir!).
    resposta('disconnected').merge(session_missing: true)
  rescue Waha::Client::Error
    resposta('unknown')
  end

  private

  def resposta(estado, codigo: nil, errado: false)
    { status: estado, connected: estado == 'connected', phone: @sessao, qr: codigo, wrong_phone: errado }
  end

  def estado_para_a_tela(status)
    desligado = Waha::Conexao.conector_desligado?(@inbox.id)
    return 'connected' if status == Reconexao::CONECTADA && !desligado

    do_pedido(@atual, status, desligado)
  end

  def do_pedido(pedido, status, desligado)
    return 'connecting' if pedido['papel'] == Pedido::GESTOR
    return 'disconnected' unless pedido['papel'] == Pedido::MEMBRO
    return 'failed' if Reconexao.qr_vencido?(pedido, status)

    com_qr = desligado && pedido['etapa'] == Pedido::QR && status == Reconexao::ESPERANDO_LEITURA
    com_qr ? 'awaiting_scan' : 'connecting'
  end

  # #3419: bloqueado pelo WhatsApp ou problema do nosso lado. O membro não põe outro número na caixa: a tela diz a quem pedir.
  def motivo(estado)
    campos = Waha::Conexoes::MotivoNaTela.campos(@inbox, estado)
    return campos unless campos[:status] == Waha::Conexoes::MotivoDaQueda::BLOQUEADO

    campos.merge(can_change_number: false, ask_names: Waha::Conexoes::QuemReconecta.new(@inbox).a_quem_pedir)
  end

  # Sem o nome guardado, a tela diz "quem gerencia".
  def quem_conecta(estado)
    estado == 'connecting' && @atual['papel'] == Pedido::GESTOR ? { other_person: @atual['nome'].to_s } : {}
  end

  def qr
    @client.qr_value(@sessao)['value']
  rescue Waha::Client::Error
    nil
  end
end
