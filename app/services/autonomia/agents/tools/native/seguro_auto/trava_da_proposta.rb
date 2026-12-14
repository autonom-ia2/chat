# A TRAVA DA PROPOSTA do Seguro Auto Justos (#3273, T14 correção 1): um lock consultivo do Postgres
# (`pg_advisory_xact_lock`) por conversa e agente, comum a todas as cotações deste agente na conversa. A proposta já
# feita "para este carro" olha OUTRAS cotações (`PropostaNoMesmoCarro`), e o lock da linha de uma cotação não as
# protege: duas chamadas quase juntas em cotações diferentes do mesmo carro passariam as duas pela conferência. Sob esta
# trava, a conferência e a reserva (ou a troca para `enviando`) são uma coisa só. Todo PUT da cotação também passa por
# ela (`ReservaDaGravacao`, T14 correção 2): nenhum PUT sai enquanto a proposta deste carro está reservada ou em convert.
#
# Curta e sem rede: só leitura e escrita no banco, numa transação própria que termina com o bloco (o lock sai no commit).
# Chamada dentro de outra transação levanta `ArgumentError` antes de travar: o lock só sairia no commit de fora e a
# reserva não estaria commitada quando a rede começa (a transação das fixtures do rspec não conta, ela não é
# `joinable`). Uma chave de 64 bits derivada dos ids, com domínio próprio, como a do `ToolRun.travar!`.
module Autonomia::Agents::Tools::Native::SeguroAuto::TravaDaProposta
  DOMINIO = 'seguro_auto/proposta'.freeze

  module_function

  # -> o valor do bloco. A espera que passa do tempo do banco sobe (`QueryCanceled`/`LockWaitTimeout`): quem chama decide.
  def com_trava(conversation_id:, agent_id:)
    raise ArgumentError, 'TravaDaProposta roda fora de transação' if ActiveRecord::Base.connection.current_transaction.joinable?

    ActiveRecord::Base.transaction do
      ActiveRecord::Base.connection.execute(
        ActiveRecord::Base.sanitize_sql_array(['SELECT pg_advisory_xact_lock(?)', chave(conversation_id, agent_id)])
      )
      yield
    end
  end

  # A trava e, dentro dela, a linha da cotação relida e travada (`FOR UPDATE`): o bloco recebe a cópia travada.
  def com_cotacao(cotacao)
    com_trava(conversation_id: cotacao.conversation_id, agent_id: cotacao.autonomia_agent_id) do
      yield Autonomia::Agents::CotacaoDeAuto.lock.find(cotacao.id)
    end
  end

  def chave(conversation_id, agent_id)
    Digest::SHA256.digest("#{DOMINIO}:#{conversation_id.to_i}:#{agent_id.to_i}")[0, 8].unpack1('q>')
  end
end
