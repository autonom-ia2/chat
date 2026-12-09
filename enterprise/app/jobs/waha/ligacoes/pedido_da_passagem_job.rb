# O que a tela pede na passagem da ligação (#3512) e que fala com o motor: recusar, cancelar, conectou e concluir (#3599).
# Fora do pedido da tela: a troca dos lados (duas tentativas) e a volta do cliente para quem passou (consulta ao motor e
# `resume`) prenderiam uma linha do servidor web por até 40 s com o motor lento (#3595). O cartão não espera a resposta:
# segue o aviso da passagem pelo ActionCable, e os tempos de cada fase (PassagemJob) cobrem este job se ele falhar.
class Waha::Ligacoes::PedidoDaPassagemJob < ApplicationJob
  queue_as :high

  ACOES = %w[recusar cancelar conectou concluir].freeze

  # Enfileira o pedido de `agent` para a passagem que está na ligação agora; false se não há passagem.
  def self.pedir(call, agent, acao)
    raise ArgumentError, acao unless ACOES.include?(acao)

    id = Waha::Ligacoes::Passagem.de(call).to_h['id']
    return false if id.nil?

    perform_later(call.id, agent.id, acao, id)
    true
  end

  # Só para a mesma passagem do pedido: uma repetição atrasada não mexe na passagem seguinte.
  def perform(call_id, user_id, acao, passagem_id)
    call = Call.waha.find_by(id: call_id)
    agent = User.find_by(id: user_id)
    return if call.nil? || agent.nil? || !ACOES.include?(acao)
    return unless Waha::Ligacoes::Passagem.de(call).to_h['id'] == passagem_id

    Waha::Ligacoes::Passagem.new(call: call, agent: agent).public_send(acao)
  rescue Waha::Ligacoes::Passagem::Mudou, Voice::CallErrors::CallAlreadyEnded
    # A passagem já mudou (outro atendeu, venceu, o cliente desligou): o aviso de quem mudou já foi para o cartão.
    nil
  end
end
