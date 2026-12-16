# O AVISO NO SINO DA PROSPECÇÃO (#3912 PR 4): o mesmo da Cotação (`Autonomia::Insurance::AvisoDoPlano`), com o tipo, o
# agente e a marca da Prospecção. Quem administra fica sabendo, fora da página Prospecção, do último dia grátis sem o OK
# e da pausa das buscas novas; quem parou a cobrança não recebe. A conta liberada pela marca do super admin não tem
# plano cobrado e não entra na passada.
class Autonomia::Prospecting::AvisoDoPlano < Autonomia::Insurance::AvisoDoPlano
  TIPO = 'prospeccao_plano'.freeze

  def self.no_ar? = true
  def self.agente = Autonomia::PlanoDeAgente::PROSPECCAO
  def self.tipo = TIPO
  def self.marca = 'prospeccao'
  def self.bloqueada?(_account) = false
  # A Prospecção não tem nome dado pela conta: o texto do aviso fala "a Prospecção".
  def self.nome_do_agente(_account) = nil
end
