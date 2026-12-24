json.payload do
  # #3530: o que é da conta nas ligações (chave e parada) é lido uma vez para a lista toda.
  ligacoes_da_conta = Autonomia::Agents::LigacoesNaTela.da_conta(Current.account)
  # #4066: e o que é da conta na opção "Responder sobre o seguro do cliente".
  seguros_da_conta = Autonomia::Agents::OpcaoDoSeguro.da_conta(Current.account)
  json.array! @agents, partial: 'api/v1/accounts/autonomia/agents/agent', as: :agent,
                       locals: { ligacoes_da_conta: ligacoes_da_conta, seguros_da_conta: seguros_da_conta }
end

# The FE store factory's SET_META mutation reads meta.total_count/meta.page on
# every list load; without a meta block it throws and the Hub shows a load error.
json.meta do
  json.total_count @agents.size
  json.page 1
end
