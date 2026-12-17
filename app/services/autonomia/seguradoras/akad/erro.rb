# O erro do cliente da Akad (#3967). `campos`: os nomes dos campos que a Akad apontou no 4xx (`errors[].field`), para quem
# chama saber o que pedir de novo; a mensagem dela não sai daqui, porque pode citar a empresa. `pode_ter_feito?`: sem
# resposta legível depois de o pedido chegar, a Akad pode ter feito o que ele pedia.
class Autonomia::Seguradoras::Akad::Erro < StandardError
  attr_reader :codigo, :campos

  def initialize(codigo, campos: [], pode_ter_feito: false)
    super(codigo)
    @codigo = codigo
    @campos = campos
    @pode_ter_feito = pode_ter_feito
  end

  def pode_ter_feito? = @pode_ter_feito
end
