# Confere o acesso da corretora na Akad com um login real (#3967), sem Bearer guardado. Nunca levanta o erro do cliente: o
# que volta é o resultado da conferência, sem o usuário nem a senha. Registrada em `Seguradoras::Fornecedores`.
class Autonomia::Seguradoras::Akad::Conferencia
  Codigos = Autonomia::Seguradoras::Akad::Codigos
  Fornecedores = Autonomia::Seguradoras::Fornecedores

  def initialize(credenciais)
    @usuario = credenciais.fetch('login').to_s
    @senha = credenciais.fetch('senha').to_s
  end

  # -> { estado:, motivo:, capacidades: }. Só a recusa do usuário ou da senha é `recusado`; o resto não julgou o acesso.
  def call
    return resultado(Fornecedores::NAO_CONFERIDO, Codigos::PEDIDO_INVALIDO) if @usuario.blank? || @senha.blank?

    Autonomia::Seguradoras::Akad::Cliente.new(usuario: @usuario, senha: @senha).entrar(cache: false)
    resultado('ok', nil)
  rescue Autonomia::Seguradoras::Akad::Erro => e
    resultado(e.codigo == Codigos::ACESSO_RECUSADO ? 'recusado' : Fornecedores::NAO_CONFERIDO, e.codigo)
  end

  private

  def resultado(estado, motivo)
    { estado: estado, motivo: motivo, capacidades: {} }
  end
end
