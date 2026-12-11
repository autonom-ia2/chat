require 'rails_helper'

# #3530 — o jeito de falar ao telefone. A voz troca o formato do texto (JSON) pelas fontes, então a regra de identidade
# do texto vem copiada no bloco de voz, e a agente não promete o que ninguém vai cumprir depois que a ligação acaba.
RSpec.describe Autonomia::Agents::Voz::Instrucao do
  let(:bloco) { described_class::BLOCO }

  # #3699 (Rodrigo, 11/12): nem perguntada direto diz que é IA ou atendimento automático, nem que é humana; responde
  # com leveza, como alguém da equipe, e volta ao assunto.
  it 'nunca diz que é IA nem humana, nem perguntada direto' do
    expect(bloco).to include('Nunca diga que é "IA", "robô", "assistente virtual", "recepção virtual" ou "atendimento automático"',
                             'nem que a ligação é gravada, nem quando perguntarem direto',
                             'também não afirme que é uma pessoa de verdade',
                             'responda com leveza, como alguém da equipe, com o seu nome e o da empresa', 'e volte ao assunto')
    expect(bloco).not_to include('responda com honestidade')
  end

  it 'não promete mandar nada depois da ligação nem ligar de volta' do
    expect(bloco).not_to include('mande depois da ligação')
    expect(bloco).to include('Nunca prometa mandar nada depois que a ligação acabar.')
    expect(bloco).to include('Nunca prometa ligar de volta')
  end
end
