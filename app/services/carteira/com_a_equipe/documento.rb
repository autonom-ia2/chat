# O CPF ou o CNPJ que ainda não está em nenhuma ficha (#4148): o que o cliente mandou ao agente e o que a equipe escreveu na tela. Fica
# cifrado e com prazo, fora do registro e dos argumentos de job.
module Carteira::ComAEquipe::Documento
  DO_CLIENTE = 'carteira:com_a_equipe:do_cliente:%<conversa>s'.freeze
  DA_EQUIPE = 'carteira:com_a_equipe:da_equipe:%<registro>s:%<cliente>s'.freeze
  PRAZO_DO_CLIENTE = 7.days
  PRAZO_DA_EQUIPE = 1.hour

  module_function

  # Preso a quem o mandou: o da ficha que passou para outro WhatsApp não é do cliente de agora (#4147).
  def do_cliente(conversa) = ler(chave_do_cliente(conversa))

  def lembrar_o_do_cliente(conversa, texto)
    guardar(chave_do_cliente(conversa), texto, PRAZO_DO_CLIENTE)
  end

  def chave_do_cliente(conversa) = format(DO_CLIENTE, conversa: Autonomia::Agents::Operate::DestinoDoSeguro.marca(conversa))
  private_class_method :chave_do_cliente

  # origem: o id do primeiro passo desta resolução. cliente: a ref de quem foi escolhido. O CPF escrito para um nunca vale para outro.
  def da_equipe(origem, cliente) = ler(format(DA_EQUIPE, registro: origem, cliente: cliente))

  def lembrar_o_da_equipe(origem, cliente, texto)
    guardar(format(DA_EQUIPE, registro: origem, cliente: cliente), texto, PRAZO_DA_EQUIPE)
  end

  def guardar(chave, texto, prazo)
    documento = Carteira::DonoDoSeguro.canonico(texto)
    Redis::Alfred.set(chave, Carteira::DonoDoSeguro.lacrar(documento), ex: prazo.to_i) if documento
  end
  private_class_method :guardar

  def ler(chave) = Carteira::DonoDoSeguro.abrir(Redis::Alfred.get(chave))
  private_class_method :ler
end
