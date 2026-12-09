# Os avisos do motor (`call.status`, `direction: outgoing`) que chegam antes de o painel gravar a ligação feita (#3509).
# O motor responde ao Ligar já chamando e avisa logo em seguida; o Ligar pode levar mais de 30 s (duas tentativas de
# 15 s e a consulta pelo `ref`), e um aviso perdido deixaria o cartão "chamando" com o cliente já falando. Os avisos
# ficam aqui, em ordem, e quem grava o registro (Waha::Ligacoes::Ligar) os aplica. Sem o número do cliente (`from`).
module Waha::Ligacoes::AvisosDeSaida
  TTL = 10.minutes.to_i

  module_function

  def guardar(inbox, evento)
    dados = evento.to_h.stringify_keys
    chave = chave(inbox.id, dados['id'])
    ::Redis::Alfred.with do |conn|
      conn.rpush(chave, dados.except('from').to_json)
      conn.expire(chave, TTL)
    end
  end

  # Tira e aplica, na ordem em que chegaram, os avisos guardados desta ligação. Lê e apaga de uma vez: de dois que
  # aplicam ao mesmo tempo, só um leva cada aviso.
  def aplicar!(inbox, call_id)
    chave = chave(inbox.id, call_id)
    avisos, = ::Redis::Alfred.with { |conn| conn.multi { |transacao| [transacao.lrange(chave, 0, -1), transacao.del(chave)] } }
    Array(avisos).each { |aviso| Waha::Ligacoes::Status.new(inbox: inbox, evento: JSON.parse(aviso)).perform }
  end

  def chave(inbox_id, call_id)
    "waha:ligacao:saida:#{inbox_id}:#{call_id}"
  end
end
