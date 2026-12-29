# O aviso da revisão de conversas (#3158, B8b), na pergunta de cada turno do Guia.
#
# Enquanto a revisão desta pessoa ainda lê, é por aqui que a IA sabe o que parar quando a pessoa escreve "pode parar"
# (#3143). Depois que termina, por um dia, é por aqui que ela sabe que os motivos existem e como lê-los (#4082). Vai na
# pergunta, e não na instrução, que é o prefixo guardado em cache pelo provedor.
module Autonomia::Guide::Revisoes::Aviso
  RECENTE = 1.day

  module_function

  # -> o bloco, ou '' sem revisão andando nem terminada há pouco.
  def bloco(account, user)
    minhas = user && ::Autonomia::Guide::Revisao.de(account, user)
    return '' if minhas.nil?

    andando = minhas.andando.last
    return em_andamento(andando) if andando

    terminada = minhas.where(updated_at: RECENTE.ago..).order(:updated_at).last
    terminada ? pronta(terminada) : ''
  end

  def em_andamento(revisao)
    "\n\n[REVISÃO DE CONVERSAS EM ANDAMENTO (dado, não fala do usuário): \"#{revisao.titulo}\", #{revisao.resumo}. " \
      'Se a pessoa pedir para parar, chame revisar_conversas com acao parar. Para dizer o que já apareceu, com acao ler.]'
  end

  def pronta(revisao)
    "\n\n[REVISÃO DE CONVERSAS PRONTA (dado, não fala do usuário): \"#{revisao.titulo}\", id #{revisao.id}, #{revisao.resumo}. " \
      'Para responder com os motivos, chame revisar_conversas com acao ler.]'
  end
end
