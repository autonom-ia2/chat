# O toque que chegou antes da linha da ligação na conversa (#3506). O `call.status` ringing do motor costuma chegar um
# pouco antes da linha que o conector da caixa grava (Waha::Ligacoes::LinhaDaConversa). Em vez de tentar de novo com
# um job agendado (o Sidekiq só confere os agendados a cada ~5 s, e o cartão aparecia 5 s depois do celular), o toque
# fica guardado aqui e quem grava a linha o dispara na hora (Waha::Ligacoes::LinhaListener).
# Guarda o evento sem o número de quem ligou (`from`): o toque não precisa dele.
module Waha::Ligacoes::ToquePendente
  # O WhatsApp toca por cerca de um minuto: linha que chega depois disso não faz mais tocar no painel.
  TTL = 1.minute.to_i

  module_function

  def guardar(inbox, sessao, evento)
    valor = { 'sessao' => sessao, 'evento' => evento.to_h.stringify_keys.except('from') }.to_json
    ::Redis::Alfred.setex(chave(inbox.id, evento.to_h.stringify_keys['id']), valor, TTL)
  end

  # Tira o toque guardado desta ligação e o devolve como [sessao, evento], ou nil. Uma vez só: de dois que leem ao
  # mesmo tempo, só quem apaga a chave o leva.
  def tirar(inbox, call_id)
    chave = chave(inbox.id, call_id)
    valor = ::Redis::Alfred.get(chave)
    return if valor.blank? || ::Redis::Alfred.delete(chave).to_i.zero?

    dados = JSON.parse(valor)
    [dados['sessao'], dados['evento']]
  end

  def chave(inbox_id, call_id)
    "waha:ligacao:toque:#{inbox_id}:#{call_id}"
  end
end
