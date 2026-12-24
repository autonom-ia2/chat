# Estado temporário, como Autonomia::Guide::Pedido. Nunca entra no banco de negócio.
class Crm::Ai::InteractiveRequest
  TTL = 30.minutes
  PREFIX = 'crm:ai:interactive:'.freeze

  def self.create(account_user:, operation:, inputs:, locale:, integration_token_id: nil)
    id = SecureRandom.uuid
    data = { 'account_id' => account_user.account_id, 'account_user_id' => account_user.id,
             'operation' => operation, 'inputs' => inputs, 'locale' => locale,
             'integration_token_id' => integration_token_id, 'status' => 'pending' }
    Redis::Alfred.set("#{PREFIX}#{id}", data.to_json, ex: TTL.to_i)
    id
  end

  def self.read(id)
    value = Redis::Alfred.get("#{PREFIX}#{id}")
    JSON.parse(value) if value.present?
  end

  # Sidekiq pode reentregar após reinício. Não repetir ferramentas nem ações de negócio.
  def self.claim(id)
    Redis::Alfred.set("#{PREFIX}#{id}:claimed", '1', nx: true, ex: TTL.to_i)
  end

  # Desde que o job começou; se nenhum começou, desde que a pessoa pediu.
  def self.segundos_sem_resposta(id)
    resta = Redis::Alfred.ttl("#{PREFIX}#{id}:claimed")
    resta = Redis::Alfred.ttl("#{PREFIX}#{id}") if resta.negative?
    TTL.to_i - resta
  end

  def self.descartar(id)
    Redis::Alfred.delete("#{PREFIX}#{id}")
  end

  # O job voltou para a fila sem ter respondido. Só muda o que ainda está sem resposta: quem respondia pode ter terminado
  # neste instante, e a resposta dele vale.
  def self.interromper(id)
    chave = "#{PREFIX}#{id}"
    Redis::Alfred.with do |conn|
      conn.watch(chave) do
        valor = conn.get(chave)
        data = valor.present? ? JSON.parse(valor) : {}
        next conn.unwatch unless data['status'] == 'pending'

        conn.multi { |transacao| transacao.set(chave, data.merge('status' => 'failed').to_json, xx: true, keepttl: true) }
      end
    end
  end

  def self.finish(id, status:, result: nil)
    data = read(id)
    return if data.nil?

    data['status'] = status
    data['result'] = result
    # KEEPTTL: a conclusão não ressuscita um pedido já expirado.
    Redis::Alfred.with { |conn| conn.set("#{PREFIX}#{id}", data.to_json, xx: true, keepttl: true) }
  end
end
