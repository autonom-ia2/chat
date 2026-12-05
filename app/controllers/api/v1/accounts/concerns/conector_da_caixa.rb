# #3326 — com o conector da caixa desligado (um membro está reconectando), ela não aparece conectada para ninguém, e o QR Code
# dele não aparece em outra tela. Nas duas telas de conexão que já existiam: a de quem gerencia e a do convite.
#
# "Conectando" só enquanto há quem espere: a sessão que perdeu a internet fica em `STARTING` sem sair dele, e a tela precisa do
# botão.
module Api::V1::Accounts::Concerns::ConectorDaCaixa
  # A tela consulta a cada 3 segundos: a sessão já conferida não é perguntada de novo ao motor a cada vez.
  SESSION_CHECK_TTL = 10.minutes
  # A sessão que não existe mais no motor (#3390, #3407): é a caixa desconectada, e o botão a refaz. `session_missing` faz a tela pedir
  # com `only_if_out`: se a sessão voltou enquanto isso, o login dela fica.
  NO_SESSION = { 'status' => 'STOPPED' }.freeze

  private

  def safe_session(client, session, missing: NO_SESSION)
    Waha::Conexoes::SemResposta.estado(client, session)
  rescue Waha::Client::NotFound
    missing
  rescue Waha::Client::Error
    {}
  end

  # #3349: a configuração da caixa é conferida antes de a tela mostrar a conexão. Sem resposta do motor, ela diz que não deu para ver.
  def check_waha_session
    key = "waha:conexoes:sessao_conferida:#{@inbox.id}:#{@inbox.channel.additional_attributes['session']}"
    return if Rails.cache.read(key)

    client = Waha::Client.new
    sessao = Waha::Conexoes::SessaoDaCaixa.new(@inbox.channel, client: client)
    Waha::Conexoes::SemResposta.consultar(:conectores) { sessao.conferir! }
    return reaproveitar_sobra if sessao.sobra?

    Rails.cache.write(key, true, expires_in: SESSION_CHECK_TTL)
  rescue Waha::Conexoes::SessaoDaCaixa::NaoConfere => e
    render_without_connection('blocked', motivo_da_recusa(e).merge(ajuda_pedida(e)))
  rescue Waha::Client::Error, Waha::Conexoes::Conector::NaoConfirmado
    render_without_connection('unknown')
  end

  # #3407 frente D: de pé, a sobra parece conectada sem levar mensagem a lugar nenhum. A tela só pede o reaproveitamento, que roda
  # num job: refazer no motor prenderia a linha do servidor a cada consulta. Se ele falhou, a tela mostra o botão de reconectar.
  def reaproveitar_sobra
    pedido = Waha::Conexoes::ReaproveitarSobraJob.pedir!(@inbox, current_user)
    render_without_connection(pedido ? 'connecting' : 'disconnected')
  end

  # #3407 E14: um membro está reconectando a caixa. A tela diz quem é e não recomeça por cima do pedido dele.
  def member_reconnecting(status)
    pedido = Waha::Conexoes::Pedido.new(@inbox.id).atual.to_h
    status == 'connecting' && pedido['papel'] == Waha::Conexoes::Pedido::MEMBRO ? { other_person: pedido['nome'].to_s } : {}
  end

  # #3407 E11: sem resposta do motor, a tela diz que o problema é do nosso lado e tenta de novo sozinha.
  def render_engine_error(error, code)
    code = Waha::Conexoes::Falha.codigo(error, code)
    render json: { error: code }, status: code == 'engine_unavailable' ? :service_unavailable : :unprocessable_entity
  end

  def render_without_connection(status, motivo = {})
    render json: { status: status, connected: false, phone: nil, qr: nil,
                   inbox: { id: @inbox.id, name: @inbox.name, channel_type: @inbox.channel_type }, **motivo }
  end

  # #3407 frente D: de quem é o número, para a tela dizer o passo.
  def render_mismatch(error)
    render json: { error: 'connector_mismatch', **motivo_da_recusa(error) }, status: :unprocessable_entity
  end

  def motivo_da_recusa(error)
    { reason: error.motivo, other_inbox: error.outra && { id: error.outra.id, name: error.outra.name } }.compact
  end

  # #3407 frente D: a equipe já foi avisada deste número e deste caso. A tela reaberta diz isso, sem mandar outro aviso.
  def ajuda_pedida(error)
    session = @inbox.channel.additional_attributes.to_h['session']
    Waha::Conexoes::PedidoDeAjuda.enviado?(@inbox.account, session, error.motivo) ? { help_sent: true } : {}
  end

  def connection_status(remote)
    status = self.class::STATUS_MAP.fetch(remote['status'], 'unknown')
    return status if status == 'unknown'

    status = status == 'connected' ? 'connecting' : 'disconnected' if connector_off?
    status == 'connecting' && stuck? ? 'disconnected' : status
  end

  # Ninguém está reconectando, e a caixa está fora por queda confirmada ou com o conector desligado.
  def stuck?
    return false if Waha::Conexoes::Pedido.new(@inbox.id).atual

    connector_off? || Waha::Conexao.abertas.find_by(inbox_id: @inbox.id)&.queda? || false
  end

  def connector_off?
    Waha::Conexao.conector_desligado?(@inbox.id)
  end
end
