require 'rails_helper'

# #3656 — o motor de voz da Realtime: a fala da agente chega em base64 a 24 kHz e segue para a ponte em PCM 16 kHz, e o
# resto de uma fala cortada pelo cliente não segue.
describe Waha::Ligacoes::Ia::MotorDeVoz::Realtime do
  let(:voz) { described_class.new(instance_double(Waha::Ligacoes::Ia::Conexao, enviar_json: nil)) }

  # O áudio (PCM 16 kHz) que vai para a ponte quando chega um pedaço da fala, a 24 kHz.
  def pedaco_da_fala(amostras, fala = 'item_1')
    delta = Base64.strict_encode64(([1000] * amostras).pack('s<*'))
    voz.traduzir({ 'type' => 'response.output_audio.delta', 'item_id' => fala, 'delta' => delta }).sole[1]
  end

  it 'a fala de 120 ms a 24 kHz vira dois quadros de 60 ms a 16 kHz' do
    expect(pedaco_da_fala(2880).bytesize).to eq(2 * Waha::Ligacoes::Ia::Audio::QUADRO)
  end

  it 'guarda o pedaço que não fecha um bloco para o próximo' do
    expect((pedaco_da_fala(5) + pedaco_da_fala(1)).unpack('s<*')).to eq([1000, 1000, 1000, 1000])
  end

  it 'depois do corte, o resto da fala cortada que ainda chega não toca; a fala nova toca' do
    pedaco_da_fala(2880)
    voz.interrompeu('item_1', 60)

    expect(pedaco_da_fala(2880)).to be_empty
    expect(pedaco_da_fala(2880, 'item_2')).not_to be_empty
  end

  it 'a fala que ainda chegava, sem nada tocando, também fica cortada' do
    pedaco_da_fala(2880)
    voz.interrompeu

    expect(pedaco_da_fala(2880)).to be_empty
  end
end
