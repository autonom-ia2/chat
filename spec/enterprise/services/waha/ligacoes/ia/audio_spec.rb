require 'rails_helper'

# #3530 — o áudio entre o motor (16 kHz) e a OpenAI Realtime (24 kHz).
describe Waha::Ligacoes::Ia::Audio do
  let(:tom) { Array.new(960) { |n| (10_000 * Math.sin(2 * Math::PI * 440 * n / 16_000.0)).round }.pack('s<*') }

  it 'sobe o quadro de 60 ms do motor para 1.440 amostras a 24 kHz' do
    expect(described_class.subir(tom).bytesize).to eq(1440 * 2)
  end

  it 'na ida e volta, o som chega quase igual' do
    volta = described_class.descer(described_class.subir(tom)).unpack('s<*')
    original = tom.unpack('s<*')

    expect(volta.size).to eq(960)
    expect(volta.zip(original).map { |a, b| (a - b).abs }.max).to be < 600
  end

  it 'quadro vazio continua vazio' do
    expect(described_class.subir(''.b)).to eq(''.b)
  end
end
