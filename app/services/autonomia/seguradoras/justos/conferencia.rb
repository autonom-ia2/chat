# Confere o acesso da corretora na Justos com um login real (#3273): o token do parceiro e o `brokerId` + CNPJ, sem
# Bearer guardado (força a chamada, e a tela não tem conta para guardar). Nunca levanta o erro do cliente: o que volta é
# o resultado da conferência, sem a data (quem grava a põe) e sem o `broker_id` nem o CNPJ. Registrada em
# `Seguradoras::Fornecedores::CATALOGO['justos']` pelo nome.
class Autonomia::Seguradoras::Justos::Conferencia
  Codigos = Autonomia::Seguradoras::Justos::Codigos

  # Letras maiúsculas e dígitos: o CNPJ com letras (Receita, desde julho de 2026) também tem 14 caracteres.
  CARACTERES_DO_CNPJ = 14
  # Erro do cliente => estado do acesso. `pedido_invalido` e `indisponivel` não são recusa: o acesso não foi julgado.
  ESTADO_POR_CODIGO = { Codigos::ACESSO_RECUSADO => 'recusado' }.freeze

  # `credenciais`: `{ 'broker_id' => ..., 'cnpj' => ... }` (os campos de `Fornecedores.campos('justos')`).
  def initialize(credenciais)
    @broker_id = credenciais.fetch('broker_id').to_s
    @cnpj = credenciais.fetch('cnpj').to_s.upcase.delete('^A-Z0-9')
  end

  # -> { estado:, motivo:, capacidades: }. CNPJ que não tem 14 caracteres (ou `broker_id` vazio) não chama a Justos.
  def call
    return resultado(Autonomia::Seguradoras::Fornecedores::NAO_CONFERIDO, Codigos::PEDIDO_INVALIDO) unless completas?

    Autonomia::Seguradoras::Justos::Cliente.new(account_id: nil, broker_id: @broker_id, cnpj: @cnpj).entrar(cache: false)
    resultado('ok', nil)
  rescue Autonomia::Seguradoras::Justos::Cliente::Erro => e
    resultado(ESTADO_POR_CODIGO.fetch(e.codigo, Autonomia::Seguradoras::Fornecedores::NAO_CONFERIDO), e.codigo)
  end

  private

  def completas?
    @broker_id.strip.present? && @cnpj.length == CARACTERES_DO_CNPJ
  end

  def resultado(estado, motivo)
    { estado: estado, motivo: motivo, capacidades: {} }
  end
end
