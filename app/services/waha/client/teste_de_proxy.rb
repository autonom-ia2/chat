# Teste de um proxy a partir do motor (#4278, calls-7 em diante), incluído em Waha::Client. Não mexe em sessão nenhuma.
# Devolve { 'ok' => true, 'status' => 200 } ou { 'ok' => false, 'error' => { 'code' => 'PROXY_TIMEOUT' } }.
# `proxy` leva a credencial: vai só no corpo do pedido, e o `scrub` do cliente a tira de qualquer erro.
module Waha::Client::TesteDeProxy
  # O motor responde depois do prazo dele; a folga deixa essa resposta chegar antes do nosso.
  FOLGA_DO_TESTE = 2

  # timeout: segundos que o motor espera pelo proxy.
  def probe_proxy(proxy, timeout:)
    post('/api/proxy/probe/http', { proxy: proxy, timeout: timeout * 1000 }, timeout: timeout + FOLGA_DO_TESTE, max_retries: 0)
  end
end
