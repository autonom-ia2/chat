# Estado temporário, como Autonomia::Guide::Pedido. Nunca entra no banco de negócio.
class Crm::Ai::InteractiveRequest
  TTL = 30.minutes
  PREFIX = 'crm:ai:interactive:'.freeze

  # `id`: o que a tela sorteou para a mensagem (#4189). Se a internet cair sem ela saber se o pedido chegou, a repetição
  # traz o mesmo id e fica com o mesmo pedido, e com a resposta que já saiu. Se o id é de outro pedido, sorteia um novo,
  # sem dizer que aquele existe.
  # -> o id do pedido.
  def self.create(account_user:, operation:, inputs:, locale:, integration_token_id: nil, id: nil) # rubocop:disable Metrics/ParameterLists
    data = { 'account_id' => account_user.account_id, 'account_user_id' => account_user.id,
             'operation' => operation, 'inputs' => inputs, 'locale' => locale,
             'integration_token_id' => integration_token_id, 'status' => 'pending' }
    return id if id && (store(id, data) || same?(id, data))

    SecureRandom.uuid.tap { |novo| store(novo, data) }
  end

  # O pedido que já existe é o mesmo: de quem pede, pelo mesmo acesso, na mesma conversa.
  def self.same?(id, data)
    atual = read(id)
    return false if atual.nil?

    campos = %w[account_id account_user_id operation integration_token_id]
    atual.slice(*campos) == data.slice(*campos) && atual.dig('inputs', 'conversation_id') == data['inputs'][:conversation_id]
  end

  # -> false quando o id já está em uso.
  def self.store(id, data)
    Redis::Alfred.set("#{PREFIX}#{id}", data.to_json, nx: true, ex: TTL.to_i)
  end
  private_class_method :store

  def self.read(id)
    value = Redis::Alfred.get("#{PREFIX}#{id}")
    JSON.parse(value) if value.present?
  end

  # Sidekiq pode reentregar após reinício. Não repetir ferramentas nem ações de negócio.
  # Vence junto com o pedido: a tela pode usar o mesmo id depois disso, e o pedido novo não pode achar a trava do velho.
  def self.claim(id)
    Redis::Alfred.with do |conn|
      # Em milissegundos: arredondada em segundos, a trava venceria antes do pedido, e um segundo job entraria.
      resta = conn.pttl("#{PREFIX}#{id}").clamp(1, TTL.to_i * 1000)
      conn.set("#{PREFIX}#{id}:claimed", '1', nx: true, px: resta)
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
