require 'rails_helper'

# O texto da resposta lido enquanto o JSON ainda chega (#4083).
RSpec.describe Autonomia::Guide::RespostaNoJson do
  let(:texto) { "Olá, \"João\"!\n\n- 1ª conversa \\ ação 🎉 fim" }

  def ler(pedacos)
    leitor = described_class.new
    [pedacos.map { |pedaco| leitor.ler(pedaco) }.join, leitor]
  end

  it 'lê o mesmo texto com o JSON cortado em qualquer ponto', :aggregate_failures do
    [{ reply: texto, confidence: 0.9 }.to_json, JSON.generate({ reply: texto, confidence: 0.9 }, ascii_only: true)].each do |json|
      (1..13).each do |tamanho|
        lido, leitor = ler(json.chars.each_slice(tamanho).map(&:join))
        expect(lido).to eq(texto)
        expect(leitor).to be_fim
      end
    end
  end

  it 'ignora os outros campos depois da resposta' do
    lido, = ler(['{ "reply" : "oi"', ', "handoff_reason": "tchau"}'])

    expect(lido).to eq('oi')
  end

  it 'JSON quebrado não derruba nada' do
    lido, leitor = ler(['{"reply":"oi \\x', ' mais"}'])

    expect(lido).to eq('')
    expect(leitor).to be_fim
  end
end
