# #3622 — a reavaliação da voz quando o nome muda (`VozDoNome.avaliar`) é uma chamada paga ao modelo. A suíte não a faz
# sem pedir: ela devolve nil, e a voz fica como estava. Spec que testa a chamada marca o exemplo com `:voz_do_nome`; spec
# que testa a regra decide o que ela devolve.
RSpec.configure do |config|
  config.before do |exemplo|
    allow(Autonomia::Agents::VozDoNome).to receive_messages(avaliar: nil) unless exemplo.metadata[:voz_do_nome]
  end
end
