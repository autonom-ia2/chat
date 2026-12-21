# #4009 — decidir se a mensagem de uma pessoa próxima é pessoal é uma chamada paga ao modelo. A suíte não a faz sem pedir:
# sem o cliente dublado, a pergunta falha como a IA fora do ar, e o agente não responde. Spec que testa a decisão passa o
# próprio `cliente`; a avaliação paga marca o exemplo com `:assunto_de_verdade`.
RSpec.configure do |config|
  config.before do |exemplo|
    next if exemplo.metadata[:assunto_de_verdade]

    allow(Autonomia::Agents::Operate::AssuntoComPessoaProxima).to receive_messages(cliente_da_conta: nil)
  end
end
