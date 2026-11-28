# Confere o login do corretor na Universal pelo Setup (#3211; separado do `Contratados::ConferirAcesso` no #3273, que
# escolhe a conferência pelo fornecedor do modelo em `Seguradoras::Fornecedores`). Nunca levanta o erro do cliente: o
# que volta é o resultado da conferência, sem a data (quem grava a põe) e sem o login nem a senha.
class Autonomia::Seguradoras::Universal::Conferencia
  Codigos = Autonomia::Seguradoras::Universal::Codigos

  # Nome do campo no Setup da Universal => a nossa chave em `capacidades`. Só o que o código usa: a tarifa de acordo
  # (`SeguroViagem::Pedido`). O `soCotacao` não é lido: todo login de corretora faz proposta (decisão do produto,
  # 25/11). O nome da esquerda é o do levantamento de fatos; a Tarefa 0b o confere na resposta real.
  CAPACIDADES = { 'tarifaAcordo' => 'tarifa_acordo' }.freeze

  # Erro do cliente => estado do acesso. `pedido_invalido` no Setup não é recusa de acesso: o login não foi julgado.
  ESTADO_POR_CODIGO = { Codigos::ACESSO_RECUSADO => 'recusado' }.freeze

  # `credenciais`: `{ 'login' => ..., 'senha' => ... }` (os campos de `Fornecedores.campos('universal')`).
  def initialize(credenciais)
    @login = credenciais.fetch('login')
    @senha = credenciais.fetch('senha')
  end

  # -> { estado:, motivo:, capacidades: }. A Universal é chamada uma vez só.
  def call
    setup = Autonomia::Seguradoras::Universal::Cliente.new(login: @login, senha: @senha).setup
    { estado: 'ok', motivo: nil, capacidades: capacidades_de(setup) }
  rescue Autonomia::Seguradoras::Universal::Cliente::Erro => e
    { estado: ESTADO_POR_CODIGO.fetch(e.codigo, Autonomia::Agents::Contratados::ConferirAcesso::ESTADO_PADRAO),
      motivo: e.codigo, capacidades: {} }
  end

  private

  def capacidades_de(setup)
    campos = setup.is_a?(Hash) ? setup : {}
    CAPACIDADES.to_h { |deles, nossa| [nossa, campos[deles] == true] }
  end
end
