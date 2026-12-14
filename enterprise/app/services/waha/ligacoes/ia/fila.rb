# Os pedidos do Rails à ponte de voz (#3530, contrato v1 §1): "a agente X atende a ligação Y". O job decide e empilha;
# a ponte (bin/ponte_de_voz) tira. O pedido vale enquanto a ligação ainda pode estar tocando: a ponte descarta o que
# venceu, e a lista inteira some sozinha se nenhuma ponte estiver de pé para ler.
module Waha::Ligacoes::Ia::Fila
  CHAVE = 'voz:comandos'.freeze
  # O motor deixa tocar até 3 min; depois disso o pedido não serve mais.
  VALE = 3.minutes.to_i

  module_function

  def pedir_atendimento(call, agent)
    pedido = { 'acao' => 'atender', 'call_id' => call.id, 'agent_id' => agent.id, 'ate' => Time.zone.now.to_i + VALE }
    Redis::Alfred.lpush(CHAVE, pedido.to_json)
    Redis::Alfred.expire(CHAVE, VALE)
  end

  # O pedido que a ponte tirou e não vai atender (está parando): volta para a frente da fila, para a outra cor pegar.
  def devolver(pedido)
    Redis::Alfred.with { |conn| conn.rpush(CHAVE, pedido.to_json) }
    Redis::Alfred.expire(CHAVE, VALE)
  end

  # O próximo pedido ainda válido, ou nil depois de `espera` segundos sem nenhum. Bloqueia: a ponte chama numa thread
  # própria, fora do laço de eventos.
  def proximo(espera:)
    _chave, bruto = Redis::Alfred.with { |conn| conn.brpop(CHAVE, timeout: espera) }
    return if bruto.nil?

    pedido = JSON.parse(bruto)
    pedido if pedido['ate'].to_i > Time.zone.now.to_i
  rescue JSON::ParserError
    nil
  end
end
