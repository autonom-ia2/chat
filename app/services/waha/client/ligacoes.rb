# Ligações de voz atendidas pelo motor (#3502, motor c2y-calls-1 da #3485), incluído em Waha::Client.
# As rotas só existem no motor com C2Y_CALLS_ENABLED; sem ela o motor responde 404.
module Waha::Client::Ligacoes
  AUDIO_PATH = '/c2y/calls/audio'.freeze
  # Atender instala a mídia da ligação no motor: dá mais tempo que o padrão.
  ACCEPT_TIMEOUT = 15

  # As ligações que o motor ainda conhece (tocando, em curso, ou que acabaram há menos de 2 min).
  def c2y_calls(session:)
    get("/api/#{session}/c2y/calls")
  end

  # Ligar para o cliente (#3509, motor com "place" em callsFeatures): o motor consulta o número e manda a oferta. `ref` é a chave de
  # idempotência do painel: o mesmo ref em até 2 min devolve a mesma ligação, sem outra oferta.
  def c2y_call_place(session:, to:, ref:)
    post("/api/#{session}/c2y/calls", { to: to, ref: ref }, timeout: ACCEPT_TIMEOUT)
  end

  def c2y_call_accept(session:, call_id:)
    post("/api/#{session}/c2y/calls/#{URI.encode_www_form_component(call_id)}/accept", nil, timeout: ACCEPT_TIMEOUT)
  end

  def c2y_call_reject(session:, call_id:)
    post("/api/#{session}/c2y/calls/#{URI.encode_www_form_component(call_id)}/reject")
  end

  def c2y_call_end(session:, call_id:)
    post("/api/#{session}/c2y/calls/#{URI.encode_www_form_component(call_id)}/end")
  end

  # O endereço do áudio no mesmo motor, para o navegador (ws:// ou wss://, conforme o http:// ou https:// do motor).
  def c2y_call_audio_url(token)
    uri = URI.parse(@base.to_s)
    scheme = uri.scheme == 'https' ? 'wss' : 'ws'
    path = "#{uri.path.to_s.chomp('/')}#{AUDIO_PATH}"
    URI::Generic.build(scheme: scheme, host: uri.host, port: uri.port, path: path, query: URI.encode_www_form(token: token)).to_s
  end
end
