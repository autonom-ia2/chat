require 'rails_helper'

# #3530 — o jeito de falar ao telefone. A voz troca o formato do texto (JSON) pelas fontes, então a regra de identidade
# do texto vem copiada no bloco de voz, e a agente não promete o que ninguém vai cumprir depois que a ligação acaba.
RSpec.describe Autonomia::Agents::Voz::Instrucao do
  let(:bloco) { described_class::BLOCO }

  it 'não se anuncia como IA e, perguntada direto, responde com honestidade' do
    expect(bloco).to include('NÃO se anuncie como "assistente virtual", "recepção virtual", "robô", "IA" ou "atendimento automático"')
    expect(bloco).to include('não finja ser humano')
    expect(bloco).to include('Se perguntarem DIRETO se você é uma IA/atendimento automático, responda com honestidade')
  end

  it 'não promete mandar nada depois da ligação nem ligar de volta' do
    expect(bloco).not_to include('mande depois da ligação')
    expect(bloco).to include('Nunca prometa mandar nada depois que a ligação acabar.')
    expect(bloco).to include('Nunca prometa ligar de volta')
  end
end
