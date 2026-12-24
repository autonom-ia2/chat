# O acesso que o desfazer do Guia devolve fica no histórico de auditoria, como toda concessão e alteração de função
# (#1782, #4085). O desfazer grava por SQL, sem o `audited` do model, então a linha é gravada aqui, na mesma transação.
module Autonomia::Guide::AcessoNaAuditoria
  DE_ACESSO = { 'AccountUser' => %w[role custom_role_id], 'CustomRole' => %w[name description permissions] }.freeze

  module_function

  # A criação desfeita sai pelo `destroy!` do model, que já se registra.
  def registrar(mudanca, account:, user:)
    colunas = DE_ACESSO[mudanca.record_type]
    return if colunas.nil? || mudanca.operacao == 'create'

    voltaram = o_que_voltou(mudanca, colunas)
    return if voltaram.empty?

    ::Enterprise::AuditLog.create!(auditable_type: mudanca.record_type, auditable_id: mudanca.record_id,
                                   action: mudanca.operacao == 'destroy' ? 'create' : 'update',
                                   associated: account, user: user, audited_changes: voltaram)
  end

  def o_que_voltou(mudanca, colunas)
    antes = mudanca.antes.slice(*colunas)
    return antes if mudanca.operacao == 'destroy'

    antes.to_h { |coluna, valor| [coluna, [mudanca.depois[coluna], valor]] }
  end
end
