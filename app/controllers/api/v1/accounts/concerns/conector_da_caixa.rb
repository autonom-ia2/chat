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
    # O número vai junto: o "Pedir ajuda" da tela do convite e do membro (#3407 frente D) o põe no e-mail para a equipe.
    render_without_connection('blocked', motivo_da_recusa(e).merge(inbox_phone: Waha::NumeroDoCelular.de(@inbox.channel)))
  rescue Waha::Client::Error, Waha::Conexoes::Conector::NaoConfirmado
    # #3451: a caixa que espera IP não tem o que fazer com o motor fora: segue "preparando", sem o botão do QR Code.
    render_without_connection(held_session? ? 'preparing' : 'unknown')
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

  # #3419: o WhatsApp bloqueou o número, ou a conexão parou por um problema do nosso lado (Waha::Conexoes::MotivoNaTela). Quem
  # gerencia e quem recebeu a caixa por convite podem pôr outro número nela; o membro vê a quem pedir.
  def motivo_na_tela(status, pode_trocar: true)
    campos = Waha::Conexoes::MotivoNaTela.campos(@inbox, status)
    return campos unless campos[:status] == Waha::Conexoes::MotivoDaQueda::BLOQUEADO

    campos.merge(can_change_number: pode_trocar, ask_names: pode_trocar ? [] : Waha::Conexoes::QuemReconecta.new(@inbox).a_quem_pedir)
  end

  # `only_if_out`: de pé, nada é pedido (#3390). `start_over`: fora, descarta o login que não voltou (#4253).
  def como_religar
    { sem_ver: ActiveModel::Type::Boolean.new.cast(params[:only_if_out]) || false,
      do_zero: ActiveModel::Type::Boolean.new.cast(params[:start_over]) || false }
  end

  # #3419: `cancel_other_number` desiste do outro número antes de ler o QR Code. Só vale com a caixa bloqueada pelo WhatsApp.
  def desistiu_do_outro_numero?
    return false unless ActiveModel::Type::Boolean.new.cast(params[:cancel_other_number])

    Waha::Conexoes::MotivoNaTela.desistir_do_outro_numero!(@inbox)
    true
  end

  # #3419: `other_number` (ler com outro número) e `same_number` (ler com o próprio número bloqueado, depois de desistir do outro)
  # mostram o QR Code na caixa bloqueada. Se o motor recusar o pedido, a escolha é desfeita: o login do bloqueado continua.
  def com_a_escolha_do_numero
    escolha = escolha_do_numero
    desfazer = Waha::Conexoes::MotivoNaTela.escolher!(@inbox, escolha) if escolha
    yield
  rescue StandardError
    desfazer&.call
    raise
  end

  def escolha_do_numero
    return Waha::Conexoes::MotivoNaTela::OUTRO if ActiveModel::Type::Boolean.new.cast(params[:other_number])

    Waha::Conexoes::MotivoNaTela::MESMO if ActiveModel::Type::Boolean.new.cast(params[:same_number])
  end

  # #3419: lendo o QR Code na caixa bloqueada, a tela diz para qual celular (o outro ou o próprio) e como voltar, também depois de
  # recarregar.
  def lendo_na_tela(status)
    return {} unless Waha::Conexoes::MotivoNaTela::COM_QR.include?(status)

    case Waha::Conexoes::MotivoNaTela.lendo(@inbox.id)
    when Waha::Conexoes::MotivoNaTela::OUTRO then { other_number: true }
    when Waha::Conexoes::MotivoNaTela::MESMO then { same_number: true }
    else {}
    end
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

  def connection_status(remote)
    return 'preparing' if preparing?(remote)

    status = self.class::STATUS_MAP.fetch(remote['status'], 'unknown')
    return status if status == 'unknown'

    status = status == 'connected' ? 'connecting' : 'disconnected' if connector_off?
    status == 'connecting' && stuck? ? 'disconnected' : status
  end

  # #3451: a caixa existe, mas a sessão só liga quando houver IP da Webshare (WhatsappProxy::Hold). Sessão que sumiu do motor não
  # é esta espera: o botão a refaz. Sem resposta do motor (`{}`), a espera continua sendo o que a pessoa precisa saber.
  def preparing?(remote)
    return false if remote.equal?(NO_SESSION)

    (remote.empty? || remote['status'] == 'STOPPED') && held_session?
  end

  def held_session?
    WhatsappProxy::Hold.held?(@inbox.channel.additional_attributes.to_h['session'])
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
