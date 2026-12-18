require 'rails_helper'

# #3659 — os dois motores de voz respondem ao mesmo contrato: a Ponte pede as mesmas coisas a qualquer um e só recebe
# eventos que ela conhece (EventosDaVoz::EVENTOS). Um nome fora da lista seria ignorado em silêncio.
describe Waha::Ligacoes::Ia::MotorDeVoz do
  let(:conexao) { instance_double(Waha::Ligacoes::Ia::Conexao, enviar_json: nil, fechar: nil) }
  let(:conhecidos) { Waha::Ligacoes::Ia::EventosDaVoz::EVENTOS }
  # A delegação ao backend das ferramentas é só do GPT-Live (#3759): a Realtime chama as ferramentas ela mesma. O corte que chega
  # depois de gravada a fala também (#3988): na Realtime, o corte é marcado na hora em que o cliente fala.
  let(:so_do_live) { %i[delegou apoio_voltou apoio_falhou cortou] }
  let(:audio) { Base64.strict_encode64(([2000] * 1600).pack('s<*')) }
  let(:silencio) { Base64.strict_encode64("\x00".b * 3200) }
  let(:chamada) { { 'type' => 'function_call', 'name' => 'consultar_base', 'arguments' => '{}', 'call_id' => 'c1' } }

  def nomes(eventos)
    eventos.map(&:first)
  end

  [described_class::Realtime, described_class::Live].each do |motor|
    it "#{motor.name.demodulize} atende a todos os pedidos da Ponte" do
      pedidos = %i[configurar saudar saudou enviar_audio orientar interrompeu devolver seguir esquecer_lembrete chegou ler fechar]

      expect(motor.new(conexao)).to respond_to(*pedidos)
      expect(motor).to respond_to(:endereco, :cabecalhos)
    end
  end

  it 'a Realtime só emite eventos que a Ponte conhece' do
    voz = described_class::Realtime.new(conexao)
    campos = { 'delta' => audio, 'item_id' => 'item_1', 'transcript' => 'Oi', 'name' => 'consultar_base', 'arguments' => '{}',
               'call_id' => 'c1', 'response' => { 'status' => 'completed' }, 'error' => { 'code' => 'insufficient_quota' } }

    emitidos = described_class::Realtime::EVENTOS.keys.flat_map { |tipo| voz.traduzir(campos.merge('type' => tipo)) }

    expect(nomes(emitidos) - conhecidos).to be_empty
    expect(nomes(emitidos).uniq).to match_array(conhecidos - so_do_live)
    expect(voz.fechar).to eq([])
  end

  it 'o Live só emite eventos que a Ponte conhece' do
    voz = described_class::Live.new(conexao)
    falha = { 'error' => { 'code' => 'insufficient_quota' } }
    silencios = Array.new(15) { { 'type' => 'session.output_audio.delta', 'delta' => silencio } }
    antes = [
      { 'type' => 'session.input_transcript.delta', 'delta' => ' Oi' },
      { 'type' => 'session.delegation.created' },
      { 'type' => 'response.event', 'event' => { 'type' => 'response.output_item.done', 'item' => chamada } },
      { 'type' => 'response.event', 'event' => { 'type' => 'response.completed', 'response' => { 'usage' => {} } } },
      { 'type' => 'response.event', 'event' => { 'type' => 'response.completed', 'response' => { 'usage' => {} } } },
      { 'type' => 'response.event', 'event' => { 'type' => 'response.failed', 'response' => falha } },
      { 'type' => 'session.output_transcript.delta', 'delta' => ' Olá' },
      { 'type' => 'session.output_audio.delta', 'delta' => audio }
    ]
    depois = [
      { 'type' => 'session.usage.updated', 'usage' => { 'seconds' => 14 } },
      { 'type' => 'session.closed', 'usage' => { 'seconds' => 20 } },
      { 'type' => 'error', 'error' => { 'code' => 'invalid_event' } }
    ]
    chegam = antes + silencios + depois
    # A entrada anda 1 s antes da voz dela: o "Tchau" por cima do fim da fala já gravada corta (`:cortou`).
    voz.enviar_audio("\x00".b * 32_000)
    tchau = { 'type' => 'session.input_transcript.delta', 'delta' => ' Tchau', 'start_ms' => 900, 'end_ms' => 1_100 }
    allow(conexao).to receive(:ler).and_return(*chegam, tchau)

    emitidos = Array.new(chegam.size + 1) { voz.ler }.flatten(1) + voz.fechar

    expect(nomes(emitidos) - conhecidos).to be_empty
    expect(nomes(emitidos).uniq).to match_array(conhecidos)
  end
end
