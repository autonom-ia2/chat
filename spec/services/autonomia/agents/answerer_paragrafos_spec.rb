require 'rails_helper'

# #4082 (termo 1.7) — tirar a frase "com base no nosso material" juntava todos os espaços da resposta: os parágrafos grudavam
# e as listas viravam uma linha só, mesmo quando a frase nem estava lá.
RSpec.describe Autonomia::Agents::Answerer do
  let(:agente) do
    Autonomia::Agents::Agent.create!(account: create(:account), name: 'Guia', agent_type: 'custom', instruction: 'Você ajuda.')
  end

  def limpar(texto)
    described_class.new(agent: agente, query: 'oi').send(:sanitize_grounding_phrase, texto, [], false)
  end

  it 'a resposta sem a frase chega como o modelo escreveu' do
    texto = "Você tem 2 caixas:\n\n- **Comercial**\n  - WhatsApp\n- **Suporte**\n\nQuer abrir uma delas?"

    expect(limpar(texto)).to eq(texto)
  end

  it 'com a frase, sai só ela, e as quebras de linha ficam', :aggregate_failures do
    expect(limpar('Com base no nosso material, temos 2 planos.')).to eq('temos 2 planos.')
    expect(limpar("Temos 2 planos com base no nosso material.\n\n- Básico\n- Pro")).to eq("Temos 2 planos \n\n- Básico\n- Pro")
  end
end
