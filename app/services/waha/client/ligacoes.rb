# Ligações de voz atendidas pelo motor (#3502, motor c2y-calls-1 da #3485), incluído em Waha::Client.
# As rotas só existem no motor com C2Y_CALLS_ENABLED; sem ela o motor responde 404.
module Waha::Client::Ligacoes
  AUDIO_PATH = '/c2y/calls/audio'.freeze
  # Atender instala a mídia da ligação no motor: dá mais tempo que o padrão.
  ACCEPT_TIMEOUT = 15
  # A gravação de uma ligação longa: o arquivo inteiro numa resposta só.
  RECORDING_TIMEOUT = 120

  # As ligações que o motor ainda conhece (tocando, em curso, ou que acabaram há menos de 2 min).
  def c2y_calls(session:, **limite)
    get("/api/#{session}/c2y/calls", **limite)
  end

  # O telefone de um `@lid`, como a sessão o conhece (#3748: quem liga para a caixa oficial com o Híbrido escondendo o
  # telefone): { 'lid' => '…@lid', 'pn' => '…@c.us' ou nil }. Só leitura.
  def phone_of_lid(session:, lid:, **limite)
    get("/api/#{URI.encode_www_form_component(session)}/lids/#{URI.encode_www_form_component(lid)}", **limite)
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

  # A gravação da ligação (#3508, c2y-calls-1 v1.1), escrita direto no `destino` (IO), sem passar pela memória: uma
  # ligação de 1 h tem ~14 MB. Devolve o sha256 que o motor anuncia no cabeçalho. 404: já confirmada, ou nunca houve.
  def c2y_call_recording(session:, call_id:, destino:)
    caminho = "/api/#{session}/c2y/calls/#{URI.encode_www_form_component(call_id)}/recording"
    opcoes = { headers: headers.merge('Accept' => 'audio/ogg'), stream_body: true, timeout: RECORDING_TIMEOUT }
    resposta = HTTParty.get("#{@base}#{caminho}", **opcoes) do |pedaco|
      destino.write(pedaco) if pedaco.code == 200
    end
    raise NotFound.new("WAHA GET #{caminho} -> 404", status: 404) if resposta.code == 404
    raise Error.new("WAHA GET #{caminho} -> #{resposta.code}", status: resposta.code) unless resposta.code == 200

    resposta.headers['x-c2y-recording-sha256']
  rescue HTTParty::Error, SocketError, Net::OpenTimeout, Net::ReadTimeout, Errno::ECONNREFUSED => e
    raise Error, "WAHA GET #{caminho} falhou: #{e.class}"
  end

  # A confirmação de que a gravação está guardada: o motor só apaga a cópia dele com o mesmo sha256 (409 se não bate).
  # 404: já confirmada antes (repetição), que vale como confirmada.
  def c2y_call_recording_confirm(session:, call_id:, sha256:)
    delete("/api/#{session}/c2y/calls/#{URI.encode_www_form_component(call_id)}/recording?#{URI.encode_www_form(sha256: sha256)}")
  rescue NotFound
    nil
  end

  # O endereço do áudio no mesmo motor, para o navegador (ws:// ou wss://, conforme o http:// ou https:// do motor).
  def c2y_call_audio_url(token)
    uri = URI.parse(@base.to_s)
    scheme = uri.scheme == 'https' ? 'wss' : 'ws'
    path = "#{uri.path.to_s.chomp('/')}#{AUDIO_PATH}"
    URI::Generic.build(scheme: scheme, host: uri.host, port: uri.port, path: path, query: URI.encode_www_form(token: token)).to_s
  end
end
