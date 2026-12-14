require 'rails_helper'

# #3659 — a saída do GPT-Live é contínua, com o silêncio junto: só a fala passa, com 100 ms de colchão no começo e as
# pausas curtas no meio.
describe Waha::Ligacoes::Ia::MotorDeVoz::FalaContinua do
  let(:fala) { described_class.new }

  def mudo
    "\x00".b * 3200
  end

  def voz
    ([2000] * 1600).pack('s<*')
  end

  it 'o silêncio antes da fala não passa' do
    expect(fala.passar(mudo)).to eq([nil, nil])
    expect(fala).not_to be_falando
  end

  it 'a fala começa no primeiro pedaço com voz e leva o pedaço anterior de colchão' do
    fala.passar(mudo)

    pcm, marco = fala.passar(voz)

    expect(marco).to eq(:comecou)
    expect(pcm).to eq(mudo + voz)
    expect(fala.numero).to eq(1)
  end

  # O colchão é do tamanho pedido: o que falta do pedaço anterior vai em silêncio, na frente dele.
  it 'com um colchão maior, o começo da fala leva silêncio antes do pedaço anterior' do
    fala = described_class.new(colchao_ms: 300)
    fala.passar(mudo)

    pcm, = fala.passar(voz)

    expect(pcm).to eq(("\x00".b * 6400) + mudo + voz)
  end

  it 'sem pedaço anterior, o colchão é só silêncio' do
    pcm, = fala.passar(voz)

    expect(pcm).to eq(mudo + voz)
  end

  it 'a pausa entre duas frases passa junto, e a fala segue a mesma' do
    fala.passar(voz)

    pausas = Array.new(14) { fala.passar(mudo) }

    expect(pausas).to all(eq([mudo, nil]))
    expect(fala.passar(voz)).to eq([voz, nil])
    expect(fala.numero).to eq(1)
  end

  it 'com 1,5 s sem voz a fala terminou: o silêncio para de passar e a próxima voz é outra fala' do
    fala.passar(voz)
    14.times { fala.passar(mudo) }

    expect(fala.passar(mudo)).to eq([nil, :terminou])
    expect(fala.passar(mudo)).to eq([nil, nil])
    expect(fala.passar(voz).last).to eq(:comecou)
    expect(fala.numero).to eq(2)
  end
end
