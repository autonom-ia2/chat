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

  # #3642 — com a leitura solta enquanto a ferramenta roda, a Realtime pode estar respondendo quando a Ponte pede a fala:
  # uma resposta por vez, e nada se perde.
  describe 'uma resposta por vez' do
    let(:conexao) do
      Class.new do
        attr_reader :enviadas

        def initialize = @enviadas = []

        def enviar_json(mensagem)
          @enviadas << mensagem
        end
      end.new
    end
    let(:voz) { described_class.new(conexao) }

    def chega(tipo, dados = {}) = voz.traduzir({ 'type' => tipo }.merge(dados))
    def tipos = conexao.enviadas.map { |mensagem| mensagem[:type] }

    it 'sem resposta no ar, o pedido sai na hora' do
      voz.seguir

      expect(tipos).to eq(%w[response.create])
    end

    it 'com a resposta no ar, o seguir e a orientação esperam o fim dela: o seguir primeiro, depois só a última orientação' do
      chega('response.created')
      voz.orientar('primeira')
      voz.orientar('segunda')
      voz.seguir

      expect(conexao.enviadas).to be_empty

      chega('response.done', 'response' => { 'status' => 'completed' })
      expect(conexao.enviadas.sole).to eq(type: 'response.create')

      chega('response.created')
      chega('response.done', 'response' => { 'status' => 'completed' })
      expect(conexao.enviadas.last.dig(:response, :instructions)).to include('segunda')
      expect(conexao.enviadas.size).to eq(2)
    end

    it 'o lembrete de espera não toma o lugar de outra orientação e cai quando a ferramenta volta' do
      chega('response.created')
      voz.orientar('fale o tardio')
      voz.orientar('segue vendo', lembrete: true)
      voz.seguir

      chega('response.done', 'response' => { 'status' => 'completed' })
      chega('response.created')
      chega('response.done', 'response' => { 'status' => 'completed' })
      chega('response.created')
      chega('response.done', 'response' => { 'status' => 'completed' })

      expect(conexao.enviadas.size).to eq(2)
      expect(conexao.enviadas.first).to eq(type: 'response.create')
      expect(conexao.enviadas.last.dig(:response, :instructions)).to include('fale o tardio')
    end

    it 'o lembrete que chega com a saída da ferramenta já na fila não entra' do
      chega('response.created')
      voz.seguir
      voz.orientar('segue vendo', lembrete: true)

      chega('response.done', 'response' => { 'status' => 'completed' })
      chega('response.created')
      chega('response.done', 'response' => { 'status' => 'completed' })

      expect(conexao.enviadas).to eq([{ type: 'response.create' }])
    end

    it 'o pedido recusado por haver resposta no ar volta para a vez e sai no fim dela' do
      voz.seguir
      chega('error', 'error' => { 'code' => described_class::NO_AR })

      chega('response.done', 'response' => { 'status' => 'completed' })

      expect(tipos).to eq(%w[response.create response.create])
    end

    it 'outro erro antes de a resposta nascer libera a vez' do
      voz.seguir
      chega('error', 'error' => { 'code' => 'invalid_value' })
      voz.orientar('de novo')

      expect(conexao.enviadas.size).to eq(2)
    end
  end
end
