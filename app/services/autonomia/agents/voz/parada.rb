# Por que a agente de IA da conta não conseguiu atender a última ligação (#3530, telas 06/07 e 30/31): a OpenAI
# recusou a saudação por falta de crédito ou por chave que não vale mais. A página da agente mostra "parada" até uma
# saudação dar certo (a ponte apaga) ou o prazo passar. O prazo existe porque o crédito pode voltar sem nenhuma
# ligação nova, e a página não pode ficar dizendo "parada" para sempre.
#
# A chave é da conta, a mesma do texto: sem crédito, as mensagens também param. Por isso a marca é da conta, não da
# agente.
module Autonomia::Agents::Voz::Parada
  SEM_CREDITO = 'sem_credito'.freeze
  CHAVE_INVALIDA = 'chave_invalida'.freeze
  # A falta de chave própria não precisa de marca: a página já sabe pelo CredentialResolver.
  SEM_CHAVE = 'sem_chave'.freeze
  VALE = 1.day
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
    Redis::Alfred.setex(chave(account_id), motivo, VALE)
  end

  def limpar(account_id)
    Redis::Alfred.delete(chave(account_id))
  end

  def motivo(account_id)
    valor = Redis::Alfred.get(chave(account_id))
    valor if [SEM_CREDITO, CHAVE_INVALIDA].include?(valor)
  end

  def chave(account_id)
    "voz:parada:#{account_id}"
  end
end
