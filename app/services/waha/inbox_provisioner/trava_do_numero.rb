# Trava pelo número do começo ao fim, lado remoto incluído: o segundo clique (ou outra conta com o mesmo número) espera o primeiro
# terminar e recebe a caixa pronta, ou cria do zero se o primeiro desfez tudo. Trava de sessão do Postgres, na mesma conexão do
# pedido, para não segurar transação aberta durante as chamadas ao motor.
class Waha::InboxProvisioner::TravaDoNumero
  def initialize(phone)
    @phone = phone
  end

  # `esperar: false`: quem chega com a trava ocupada não espera, e recebe `rebuild_in_progress`.
  def segurar(esperar: true)
    ActiveRecord::Base.connection_pool.with_connection do |connection|
      key = connection.quote("waha_inbox:#{@phone}")
      pegar!(connection, key, esperar)
      begin
        yield
      ensure
        connection.select_value("SELECT pg_advisory_unlock(hashtextextended(#{key}, 0))")
      end
    end
  end

  private

  def pegar!(connection, key, esperar)
    return connection.execute("SELECT pg_advisory_lock(hashtextextended(#{key}, 0))") if esperar
    return if connection.select_value("SELECT pg_try_advisory_lock(hashtextextended(#{key}, 0))")

    raise Waha::InboxProvisioner::Error, 'rebuild_in_progress'
  end
end
