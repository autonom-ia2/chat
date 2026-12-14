# Por que a agente de IA da conta não conseguiu atender a última ligação (#3530, telas 06/07 e 30/31): a OpenAI
# recusou a saudação por falta de crédito ou por chave que não vale mais. A página da agente mostra "parada" até uma
# saudação dar certo (a ponte apaga), a chave da conta ser trocada ou salva de novo depois da marca, ou o prazo
# passar. O prazo existe porque o crédito pode voltar sem nenhuma ligação nova nem troca de chave; a próxima ligação
# tenta de novo mesmo com a marca, e a saudação que der certo apaga.
#
# A chave é da conta, a mesma do texto: sem crédito, as mensagens também param. Por isso a marca é da conta, não da
# agente.
module Autonomia::Agents::Voz::Parada
  SEM_CREDITO = 'sem_credito'.freeze
  CHAVE_INVALIDA = 'chave_invalida'.freeze
  # A falta de chave própria não precisa de marca: a página já sabe pelo CredentialResolver.
  SEM_CHAVE = 'sem_chave'.freeze
  VALE = 6.hours
  CODIGOS_DE_CHAVE_INVALIDA = %w[invalid_api_key].freeze

  module_function

  # O motivo pelo erro que a Realtime mandou (`error.code` / `error.type`), ou nil quando não é falta de crédito nem
  # chave recusada (rede, servidor da OpenAI): esses não param a agente.
  def motivo_do_erro(erro)
    codigos = [erro.to_h['code'], erro.to_h['type']].compact.map(&:to_s)
    return SEM_CREDITO if codigos.intersect?(Crm::Ai::ResponsesClient::Error::SEM_CREDITO)

    CHAVE_INVALIDA if codigos.intersect?(CODIGOS_DE_CHAVE_INVALIDA)
  end

  def marcar(account_id, motivo)
    Redis::Alfred.setex(chave(account_id), "#{motivo}:#{Time.current.to_f}", VALE)
  end

  def limpar(account_id)
    Redis::Alfred.delete(chave(account_id))
  end

  # O motivo, ou nil. A marca anterior à última vez que a chave da conta foi salva não vale: quem trocou a chave ou pôs
  # crédito e salvou de novo não vê "parada".
  def motivo(account_id)
    motivo, quando = Redis::Alfred.get(chave(account_id)).to_s.split(':', 2)
    return unless [SEM_CREDITO, CHAVE_INVALIDA].include?(motivo)

    salva = Integrations::Hook.where(account_id: account_id, app_id: 'crm_kanban_ai').maximum(:updated_at)
    # Com fração de segundo: a chave trocada no mesmo segundo da falha já vale.
    motivo if salva.nil? || salva.to_f < quando.to_f
  end

  def chave(account_id)
    "voz:parada:#{account_id}"
  end
end
