class Api::V1::Accounts::Autonomia::InviteConnectionsController < Api::V1::Accounts::BaseController
  include Api::V1::Accounts::Concerns::ConectorDaCaixa

  before_action :fetch_inbox, only: [:connection, :reconnect, :request_code]
  before_action :check_waha_session, only: [:connection]

  STATUS_MAP = {
    'WORKING' => 'connected',
    'SCAN_QR_CODE' => 'awaiting_scan',
    'STARTING' => 'connecting',
    'FAILED' => 'failed',
    'STOPPED' => 'disconnected'
  }.freeze

  def show
    inbox = invite_connection_inbox(include_connected: true)
    return render json: { inbox: nil } if inbox.blank?

    render json: {
      inbox: inbox_payload(inbox),
      connected: invite_connection_status(inbox) == 'connected'
    }
  end

  def connection
    session = waha_session(@inbox)
    client = Waha::Client.new
    remote = safe_session(client, session)
    status = connection_status(remote)
    mark_connected!(@inbox) if status == 'connected'

    render json: {
      status: status,
      connected: status == 'connected',
      session_missing: remote.equal?(NO_SESSION),
      phone: remote.dig('me', 'id').to_s.split('@').first.presence || session,
      qr: (safe_qr(client, session) if status == 'awaiting_scan'),
      inbox: inbox_payload(@inbox),
      **member_reconnecting(status),
      **(status == 'connected' ? Waha::Conexoes::PorQuemGerencia.new(@inbox, client: client).conectou!(remote) : {}),
      **lendo_na_tela(status),
      **motivo_na_tela(status)
    }
  end

  def reconnect
    # #3326: o mesmo caminho de quem gerencia, que também liga a sessão parada (antes o convidado esperava sem fim). Desde a #3407,
    # também refaz a sessão que não existe mais no motor.
    return head :ok if desistiu_do_outro_numero?

    sem_ver = ActiveModel::Type::Boolean.new.cast(params[:only_if_out]) || false
    com_a_escolha_do_numero { Waha::Conexoes::PorQuemGerencia.new(@inbox).reconectar!(Current.user, sem_ver: sem_ver, refazer: true) }
    render json: { status: 'connecting' }
  rescue Waha::Conexoes::SessaoDaCaixa::NaoConfere => e
    render_mismatch(e)
  rescue Waha::Client::Error, Waha::Conexoes::Conector::NaoConfirmado => e
    Rails.logger.error("[Waha] invited reconnect failed for inbox #{@inbox.id}: #{e.message}")
    render_engine_error(e, 'reconnect_failed')
  end

  # #3407 E13: o código para conectar sem o QR Code.
  def request_code
    render json: { code: Waha::Conexoes::CodigoDePareamento.new(@inbox).pedir! }
  rescue Waha::Conexoes::CodigoDePareamento::Recusa => e
    render json: { error: e.message }, status: :unprocessable_entity
  rescue Waha::Client::Error => e
    Rails.logger.error("[Waha] invited pairing code failed for inbox #{@inbox.id}: #{e.class}")
    render_engine_error(e, 'code_failed')
  end

  private

  def fetch_inbox
    @inbox = invite_connection_inbox(inbox_id: params[:inbox_id], include_connected: true)
    render json: { error: 'not_found' }, status: :not_found if @inbox.blank?
  end

  def invite_connection_inbox(inbox_id: nil, include_connected: false)
    Current.account.inboxes.where(channel_type: 'Channel::Api').includes(:channel).find do |inbox|
      next false if inbox_id.present? && inbox.id != inbox_id.to_i

      connection = invite_connection_attributes(inbox)
      next false if connection['user_id'].to_i != Current.user.id
      next false if !include_connected && connection['status'] == 'connected'

      waha_inbox?(inbox)
    end
  end

  def invite_connection_attributes(inbox)
    attrs = (inbox.channel.additional_attributes || {}).to_h
    attrs['autonomia_invite_connection'] || {}
  end

  def waha_inbox?(inbox)
    attrs = (inbox.channel.additional_attributes || {}).to_h
    attrs['provider'] == 'waha'
  end

  def waha_session(inbox)
    (inbox.channel.additional_attributes || {}).to_h['session']
  end

  def invite_connection_status(inbox)
    invite_connection_attributes(inbox)['status']
  end

  def mark_connected!(inbox)
    channel = inbox.channel
    attrs = (channel.additional_attributes || {}).to_h
    connection = (attrs['autonomia_invite_connection'] || {}).merge(
      'status' => 'connected',
      'connected_at' => Time.current.iso8601
    )
    channel.update!(additional_attributes: attrs.merge('autonomia_invite_connection' => connection))
  end

  def inbox_payload(inbox)
    {
      id: inbox.id,
      name: inbox.name,
      channel_type: inbox.channel_type
    }
  end

  def safe_qr(client, session)
    client.qr_value(session)['value']
  rescue StandardError
    nil
  end
end
