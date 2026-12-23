require 'rails_helper'

# O tempo de cada etapa de uma resposta do Guia (#4082): só números, no diagnóstico do turno.
RSpec.describe Autonomia::Guide::Tempos do
  let(:relogio) { [100.0] }

  before do
    allow(Process).to receive(:clock_gettime).and_call_original
    allow(Process).to receive(:clock_gettime).with(Process::CLOCK_MONOTONIC) { relogio.first }
  end

  def passar(milissegundos)
    relogio[0] += milissegundos / 1000.0
  end

  def ida(tempos, milissegundos)
    passar(milissegundos)
    terminou_em = relogio.first
    passar(50) # a gravação do consumo, antes do aviso
    tempos.ida(tokens: { in: 100, cached: 60, out: 5 }, latency_ms: milissegundos, terminou_em: terminou_em)
  end

  it 'separa o preparo, a busca, as idas e as ferramentas', :aggregate_failures do
    tempos = described_class.new
    tempos.medir(:agente) { passar(20) }
    passar(5)
    tempos.medir(:resposta) do
      passar(300)
      ida(tempos, 4_000)
      passar(700)
      ida(tempos, 3_000)
    end

    expect(tempos.to_h).to include('agente_ms' => 20, 'busca_ms' => 300, 'preparo_ms' => 325, 'modelo_ms' => 7_000,
                                   'ferramentas_ms' => 750, 'resposta_ms' => 8_100)
    expect(tempos.to_h['idas']).to eq([{ 'inicio_ms' => 325, 'ms' => 4_000, 'in' => 100, 'cached' => 60, 'out' => 5 },
                                       { 'inicio_ms' => 5_075, 'ms' => 3_000, 'in' => 100, 'cached' => 60, 'out' => 5 }])
  end

  it 'devolve o que o bloco devolveu, soma a etapa repetida e deixa o erro seguir', :aggregate_failures do
    tempos = described_class.new

    expect(tempos.medir(:tela) { passar(10) && :bloco }).to eq(:bloco)
    expect { tempos.medir(:tela) { passar(15) && raise(ArgumentError) } }.to raise_error(ArgumentError)
    expect(tempos.to_h).to eq('tela_ms' => 25)
  end

  it 'mede a espera na fila, e o relógio atrasado de outra máquina não vira número negativo', :aggregate_failures do
    freeze_time do
      expect(described_class.new(enfileirado_em: 2.seconds.ago).to_h).to eq('fila_ms' => 2_000)
      expect(described_class.new(enfileirado_em: 1.second.from_now).to_h).to eq('fila_ms' => 0)
      expect(described_class.new.to_h).to eq({})
    end
  end

  it 'a conta que falha não derruba a resposta: sai sem tempos' do
    expect(described_class.new(enfileirado_em: 'sem hora').to_h).to eq({})
  end
end
