# As 24 h do teste do agente passaram (#4087, `Autonomia::Agents::Teste`): a conversa dele volta para a equipe. Se a pessoa
# ligou o agente ou começou outro teste nesse meio tempo, nada muda.
class Autonomia::Agents::VencerTesteJob < ApplicationJob
  queue_as :low

  def perform(account_id)
    account = Account.find_by(id: account_id)
    Autonomia::Agents::Teste.new(account).vencer! if account
  end
end
