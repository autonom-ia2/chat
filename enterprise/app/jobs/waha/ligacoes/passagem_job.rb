# O tempo de uma fase da passagem da ligação acabou (#3512): colega não atendeu (30 s), áudio dele não conectou (10 s)
# ou a rodada de quem passou sumiu (30 s / 60 s). Só age se a passagem ainda for a mesma, na mesma fase.
class Waha::Ligacoes::PassagemJob < ApplicationJob
  queue_as :high

  def perform(call_id, passagem_id, fase)
    call = Call.waha.find_by(id: call_id)
    return if call.nil?

    Waha::Ligacoes::Passagem.new(call: call).venceu(passagem_id, fase)
  rescue Waha::Ligacoes::Passagem::Mudou
    # A troca que o vigia tentou (o lado extra chegou atrasado) não saiu: a passagem já voltou para quem passou.
    nil
  end
end
