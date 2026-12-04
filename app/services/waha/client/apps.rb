# Os Apps de uma sessão no motor WAHA (o conector de mensagens e o de números brasileiros), incluído em Waha::Client.
module Waha::Client::Apps
  def create_app(session:, app_id:, config:, app: 'chatwoot')
    post('/api/apps', { id: app_id, session: session, app: app, enabled: true, config: config })
  end

  # limite: Waha::Client::LIMITE_DA_TELA quando a consulta é feita dentro de um pedido de tela.
  def list_apps(session, **limite)
    get("/api/apps?session=#{session}", **limite)
  end

  def get_app(app_id)
    get("/api/apps/#{app_id}")
  end

  def update_app(app_id, app)
    put("/api/apps/#{app_id}", app)
  end

  def delete_app(app_id)
    delete("/api/apps/#{app_id}")
  end
end
