# Espera com música e passagem da ligação para um colega (#3512, motor com `callsFeatures: ["hold"]`), incluído em Waha::Client.
# Contrato: comentário da #3512. O motor não conhece atendentes: só põe em espera, tira da espera (fechando o lado
# extra) e troca o lado extra pelo principal. Quem passa, para quem e os tempos-limite ficam no painel.
module Waha::Client::Espera
  # `limite`: Waha::Client::LIMITE_DA_TELA quando quem pede é a tela da ligação (#3599).
  def c2y_call_hold(session:, call_id:, **limite)
    post("/api/#{session}/c2y/calls/#{URI.encode_www_form_component(call_id)}/hold", nil, **limite)
  end

  def c2y_call_resume(session:, call_id:, **limite)
    post("/api/#{session}/c2y/calls/#{URI.encode_www_form_component(call_id)}/resume", nil, **limite)
  end

  # 409 quando o lado extra não está conectado: nada muda no motor. Feita fora do pedido da tela (PedidoDaPassagemJob ou
  # o aviso do motor), com duas tentativas (Waha::Ligacoes::Passagem#trocar).
  def c2y_call_handover(session:, call_id:)
    post("/api/#{session}/c2y/calls/#{URI.encode_www_form_component(call_id)}/handover", timeout: 6)
  end

  # O motor baixa a música (até 10 s), confere o sha256 e o formato; com erro, a música da sessão não muda.
  def c2y_calls_music_put(session:, url:, sha256:)
    put("/api/#{session}/c2y/calls/music", { url: url, sha256: sha256 }, timeout: 30)
  end

  def c2y_calls_music_delete(session:)
    delete("/api/#{session}/c2y/calls/music")
  end
end
