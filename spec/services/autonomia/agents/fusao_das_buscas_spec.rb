require 'rails_helper'

RSpec.describe Autonomia::Agents::FusaoDasBuscas do
  let(:trecho) { Struct.new(:id, :neighbor_distance) }

  it 'puts first what both searches found, with the closer distance, and then the first of each one', :aggregate_failures do
    da_mensagem = [trecho.new(1, 0.40), trecho.new(2, 0.45), trecho.new(3, 0.50)]
    da_reescrita = [trecho.new(4, 0.30), trecho.new(2, 0.35)]

    fundidos = described_class.fundir([da_mensagem, da_reescrita])

    expect(fundidos.map(&:id)).to eq([2, 1, 4, 3])
    expect(fundidos.first.neighbor_distance).to eq(0.35)
  end

  describe '.de_cada_uma' do
    it 'shares the embedding budget of the turn: the next search starts only while one more try fits', :aggregate_failures do
      allow(Autonomia::Agents::VetorDaPergunta).to receive(:agora).and_return(10.0, 13.0)
      buscadas = []

      fundidos = described_class.de_cada_uma(%w[mensagem reescrita], tolerante: true) do |pergunta, inicio|
        buscadas << [pergunta, inicio]
        [trecho.new(1, 0.4)]
      end

      expect(buscadas).to eq([['mensagem', 10.0]])
      expect(fundidos.map(&:id)).to eq([1])
    end

    it 'runs every search when it measures, and lets a failure through' do
      falha = Autonomia::Agents::EmbeddingService::EmbeddingError.new('network_timeout')

      expect { described_class.de_cada_uma(%w[mensagem reescrita], tolerante: false) { |pergunta| pergunta == 'reescrita' ? raise(falha) : [] } }
        .to raise_error(falha)
    end
  end

  it 'keeps the distance of the search that measured it when the other found the piece only by words' do
    fundidos = described_class.fundir([[trecho.new(1, nil)], [trecho.new(1, 0.42)]])

    expect(fundidos.sole.neighbor_distance).to eq(0.42)
  end
end
