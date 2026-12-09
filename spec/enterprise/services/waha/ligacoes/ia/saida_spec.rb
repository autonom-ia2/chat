require 'rails_helper'

# #3530 — a fala da agente sai para o motor um quadro de 60 ms por vez, e para quando o cliente fala por cima.
describe Waha::Ligacoes::Ia::Saida do
  let(:saida) { described_class.new }
  let(:audio) { Waha::Ligacoes::Ia::Audio }
  # 120 ms a 24 kHz (2.880 amostras), em base64, como a Realtime manda.
  let(:pedaco) { Base64.strict_encode64(([1000] * 2880).pack('s<*')) }

  it 'sem fala na fila, sai silêncio do tamanho do quadro' do
    expect(saida.quadro).to eq(audio::SILENCIO)
    expect(saida).not_to be_tocando
  end

  it 'a fala vira dois quadros de 60 ms a 16 kHz' do
    saida.acrescentar(pedaco, 'item_1')

    expect([saida.quadro.bytesize, saida.quadro.bytesize]).to eq([audio::QUADRO, audio::QUADRO])
    expect(saida).not_to be_tocando
  end

  it 'guarda o pedaço que não fecha um bloco para o próximo' do
    saida.acrescentar(Base64.strict_encode64(([1000] * 5).pack('s<*')), 'item_1')
    saida.acrescentar(Base64.strict_encode64(([1000] * 1).pack('s<*')), 'item_1')

    expect(saida.quadro.unpack('s<*').first(4)).to eq([1000, 1000, 1000, 1000])
  end

  it 'o cliente fala por cima: esvazia a fila e diz quanto da fala tocou' do
    saida.acrescentar(pedaco, 'item_1')
    saida.quadro

    expect(saida.interromper).to eq(['item_1', 60])
    expect(saida).not_to be_tocando
  end

  it 'o cliente fala por cima da saudação: ela para de tocar' do
    saida.acrescentar_pcm(audio::SILENCIO * 3)
    saida.quadro

    expect(saida.interromper).to be_nil
    expect(saida).not_to be_tocando
  end

  it 'com duas falas na fila, corta a que está tocando, no ponto em que ela está' do
    saida.acrescentar(pedaco, 'item_1')
    saida.acrescentar(pedaco, 'item_2')
    3.times { saida.quadro }

    expect(saida.interromper).to eq(['item_2', 60])
  end

  it 'depois do corte, o resto da fala cortada que ainda chega não toca; a fala nova toca' do
    saida.acrescentar(pedaco, 'item_1')
    saida.quadro
    saida.interromper

    saida.acrescentar(pedaco, 'item_1')
    expect(saida).not_to be_tocando

    saida.acrescentar(pedaco, 'item_2')
    expect(saida).to be_tocando
  end

  it 'a fala que ainda chegava, sem nada tocando, também fica cortada' do
    saida.acrescentar(pedaco, 'item_1')
    2.times { saida.quadro }
    saida.interromper

    saida.acrescentar(pedaco, 'item_1')
    expect(saida).not_to be_tocando
  end

  it 'a próxima fala ainda não começou: corta no zero' do
    saida.acrescentar(pedaco, 'item_1')
    saida.acrescentar(pedaco, 'item_2')
    2.times { saida.quadro }

    expect(saida.interromper).to eq(['item_2', 0])
  end

  it 'sem fala tocando, não há o que cortar' do
    expect(saida.interromper).to be_nil
  end
end
