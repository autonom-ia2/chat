class Api::V1::Accounts::WahaInboxesController < Api::V1::Accounts::BaseController
  include Api::V1::Accounts::Concerns::ConectorDaCaixa

  before_action :fetch_inbox, only: [:connection, :reconnect, :request_code, :help]
  before_action :fetch_visible_inbox, only: [:status]
  before_action :ensure_waha_inbox, only: [:connection, :reconnect, :request_code, :help, :status]
  before_action :check_waha_session, only: [:connection]

  # Estados internos do motor mapeados para termos neutros (whitelabel).
  STATUS_MAP = {
    'WORKING' => 'connected',
    'SCAN_QR_CODE' => 'awaiting_scan',
    'STARTING' => 'connecting',
    'FAILED' => 'failed',
    'STOPPED' => 'disconnected'
  }.freeze

  def create
    authorize ::Inbox
    result = Waha::InboxProvisioner.new(
      account: Current.account,
      phone: permitted_create_params[:phone],
      display_name: permitted_create_params[:name],
      ai_agent: permitted_create_params[:ai_agent],
      api_access_token: api_access_token
    ).perform

    render json: { id: result.inbox.id, name: result.inbox.name, existing: result.existing }, status: :ok
  rescue Waha::InboxProvisioner::Error => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  # #3407 frente D: "Pedir ajuda" na criação, com o número numa caixa de outra conta ou em outro sistema. Ainda não há caixa.
  def creation_help
    authorize ::Inbox, :create?
    dados = params.permit(:phone, :reason)
    render_help(Waha::Conexoes::PedidoDeAjuda.new(account: Current.account, user: current_user, caso: dados[:reason], numero: dados[:phone]))
  end

  # Saúde + QR. Não retorna nenhum termo interno do motor.
  def connection
    session = waha_session
    client = Waha::Client.new
    remote = safe_session(client, session)
    status = connection_status(remote)
    # Fora de "esperando leitura" não há QR Code, e o motor seguraria o pedido (Waha::Client::QR_TIMEOUT).
    qr = safe_qr(client, session) if status == 'awaiting_scan'

    render json: {
      status: status,
      connected: status == 'connected',
      session_missing: remote.equal?(NO_SESSION),
      phone: remote.dig('me', 'id').to_s.split('@').first.presence || session,
      qr: qr,
      **member_reconnecting(status),
      **(status == 'connected' ? Waha::Conexoes::PorQuemGerencia.new(@inbox, client: client).conectou!(remote) : {})
    }
  end

  # #3407 frente D: "Pedir ajuda" na tela de conexão. O número é o da caixa.
  def help
    caso = params.permit(:reason)[:reason]
    render_help(Waha::Conexoes::PedidoDeAjuda.new(account: Current.account, user: current_user, caso: caso, numero: waha_session, inbox: @inbox))
  end

  # Só o estado da conexão (#1941, item 5), para a faixa da lista da caixa: quem vê a caixa vê se ela está conectada.
  # Sem QR e sem telefone (o QR pareia o número: só admin, em `connection`). Guardado 30 s por caixa, para a lista
  # aberta em vários atendentes não consultar o motor a cada abertura.
  STATUS_TTL = 30.seconds
  # Os estados em que a faixa pede ação, e só neles vai quem reconecta.
  OUT_STATUSES = %w[awaiting_scan failed disconnected].freeze

  def status
    key = Waha::Conexao.chave_do_estado(@inbox.id)
    status = Rails.cache.read(key)
    unless status
      status = connection_status(safe_session(Waha::Client.new, waha_session))
      # "unknown" não fica guardado aqui: sem resposta do motor, quem segura por alguns segundos é Waha::Conexoes::SemResposta.
      Rails.cache.write(key, status, expires_in: STATUS_TTL) unless status == 'unknown'
    end
    render json: { status: status, connected: status == 'connected' }.merge(OUT_STATUSES.include?(status) ? who_reconnects : {})
  end

  # Reinicia o pareamento (gera novo QR).
  def reconnect
    sem_ver = ActiveModel::Type::Boolean.new.cast(params[:only_if_out]) || false
    Waha::Conexoes::PorQuemGerencia.new(@inbox).reconectar!(Current.user, sem_ver: sem_ver, refazer: true)
    render json: { status: 'connecting' }
  rescue Waha::Conexoes::SessaoDaCaixa::NaoConfere => e
    render_mismatch(e)
  rescue Waha::Client::Error, Waha::Conexoes::Conector::NaoConfirmado => e
    # Detalhe só nos logs; ao cliente, código estável (pode conter resposta do motor).
    Rails.logger.error("[Waha] reconnect failed for inbox #{@inbox.id}: #{e.message}")
    render_engine_error(e, 'reconnect_failed')
  end

  # #3407 E13: o código para conectar sem o QR Code.
  def request_code
    render json: { code: Waha::Conexoes::CodigoDePareamento.new(@inbox).pedir! }
  rescue Waha::Conexoes::CodigoDePareamento::Recusa => e
    render json: { error: e.message }, status: :unprocessable_entity
  rescue Waha::Client::Error => e
    Rails.logger.error("[Waha] pairing code failed for inbox #{@inbox.id}: #{e.class}")
    render_engine_error(e, 'code_failed')
  end

  private

  # QR + reconectar são ações sensíveis (mutam/expoem pareamento): exigem admin.
  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize @inbox, :update?
  end

  def fetch_visible_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize @inbox, :show?
  end

  def ensure_waha_inbox
    return if @inbox.channel.is_a?(Channel::Api) && waha_attributes['provider'] == 'waha'

    render json: { error: 'not_a_waha_inbox' }, status: :unprocessable_entity
  end

  # #3326: como esta pessoa reconecta a caixa, ou a quem pedir.
  def who_reconnects
    quem = Waha::Conexoes::QuemReconecta.new(@inbox)
    caminho = quem.caminho(Current.user, Current.account_user)
    { reconnect_via: caminho, ask_names: caminho ? [] : quem.a_quem_pedir }
  end

  def waha_attributes
    (@inbox.channel.additional_attributes || {}).to_h
  end

  def waha_session
    waha_attributes['session']
  end

  def safe_qr(client, session)
    client.qr_value(session)['value']
  rescue StandardError
    nil
  end

  def permitted_create_params
    params.permit(:phone, :name, :ai_agent)
  end

  # `sent` e `already_sent`: a equipe foi avisada. `not_configured` e `limit_reached`: a tela abre a Central de Ajuda. O caso que
  # o motor não confirma é recusado (422, a tela também abre a Central). A falha, inclusive do motor, deixa tentar de novo.
  def render_help(pedido)
    resultado = pedido.enviar!
    return render json: { error: 'invalid_help_request' }, status: :unprocessable_entity if resultado == :not_this_case
    return render json: { error: 'help_failed' }, status: :service_unavailable if resultado == :failed

    render json: { status: resultado }
  rescue Waha::Client::Error
    render json: { error: 'help_failed' }, status: :service_unavailable
  end

  def api_access_token
    (current_user.access_token || current_user.create_access_token).token
  end
end
