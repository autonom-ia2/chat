# #3590 — a reescrita da busca (`RetrievalQuery.reescrever`) é uma chamada paga ao modelo, a mais em cada turno com
# conversa. A suíte não a faz sem pedir: ela devolve nil, e a busca segue com a mensagem como veio. Spec que testa a
# reescrita marca o exemplo com `:reescrita_da_busca` e decide o que ela devolve.
RSpec.configure do |config|
  config.before do |exemplo|
    allow(Autonomia::Agents::RetrievalQuery).to receive(:reescrever).and_return(nil) unless exemplo.metadata[:reescrita_da_busca]
  end
end
