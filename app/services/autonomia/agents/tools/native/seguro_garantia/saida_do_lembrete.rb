# O LEMBRETE DE VENCIMENTO CHEGOU? (#3991, `LembreteDeVencimento`) Lê a mensagem no canal (`Operate::SaidaDaMensagem`).
# A mensagem apagada, que virou nota ou que o canal recusou não chegou: a equipe manda. A que saiu só conta como entregue com a
# entrega confirmada, ou depois de `ESPERA` sem falha, porque a Meta recusa um modelo depois de devolver o id dele. A que o canal não
# confirmou na espera também vai para a equipe.
module Autonomia::Agents::Tools::Native::SeguroGarantia::SaidaDoLembrete
  # Um pouco menos de um dia, para a varredura do dia seguinte já contar.
  ESPERA = 20.hours

  module_function

  # -> :entregue, :nao_saiu, :sem_confirmacao ou nil (ainda esperando).
  def desfecho(mensagem, enviada_em)
    estado = estado(mensagem)
    return :nao_saiu if estado == :falhou
    return :entregue if estado == :saiu && confirmada?(mensagem)
    return if Time.zone.parse(enviada_em.to_s) > ESPERA.ago

    estado == :saiu ? :entregue : :sem_confirmacao
  end

  def estado(mensagem)
    return :falhou if mensagem.nil? || mensagem.private?

    Autonomia::Agents::Operate::SaidaDaMensagem.estado(mensagem)
  end

  def confirmada?(mensagem)
    mensagem.delivered? || mensagem.read?
  end
end
