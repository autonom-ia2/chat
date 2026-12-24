# O CPF ou o CNPJ que ainda não está em nenhuma ficha (#4148): o que o cliente mandou ao agente e o que a equipe escreveu na tela. Fica
# cifrado e com prazo, fora do registro e dos argumentos de job.
module Carteira::ComAEquipe::Documento
  DO_CLIENTE = 'carteira:com_a_equipe:do_cliente:%<conversa>s'.freeze
  DA_EQUIPE = 'carteira:com_a_equipe:da_equipe:%<registro>s'.freeze
  PRAZO_DO_CLIENTE = 7.days
  PRAZO_DA_EQUIPE = 1.hour

  module_function

  def do_cliente(conversa) = ler(format(DO_CLIENTE, conversa: conversa.id))

  def lembrar_o_do_cliente(conversa, texto)
    guardar(format(DO_CLIENTE, conversa: conversa.id), texto, PRAZO_DO_CLIENTE)
  end

  # origem: o id do primeiro passo desta resolução.
  def da_equipe(origem) = ler(format(DA_EQUIPE, registro: origem))

  def lembrar_o_da_equipe(origem, texto) = guardar(format(DA_EQUIPE, registro: origem), texto, PRAZO_DA_EQUIPE)

  def guardar(chave, texto, prazo)
    documento = Carteira::DonoDoSeguro.canonico(texto)
    Redis::Alfred.set(chave, Carteira::DonoDoSeguro.lacrar(documento), ex: prazo.to_i) if documento
  end
  private_class_method :guardar

  def ler(chave) = Carteira::DonoDoSeguro.abrir(Redis::Alfred.get(chave))
  private_class_method :ler
end
