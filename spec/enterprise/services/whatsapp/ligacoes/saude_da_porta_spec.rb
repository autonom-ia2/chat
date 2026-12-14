require 'rails_helper'

# #3759, item 1: a porta que cai faz a ligação tocar para a equipe; um soluço não derruba, e ela volta sozinha.
describe Whatsapp::Ligacoes::SaudeDaPorta do
  after { Redis::Alfred.delete(described_class::CHAVE) }

  it 'sem batimento, está no ar' do
    expect(described_class.no_ar?).to be(true)
  end

  it 'cai só depois de 3 batimentos ruins seguidos, e volta com 2 bons' do
    2.times { described_class.bateu!('timeout') }
    expect(described_class.no_ar?).to be(true)

    described_class.bateu!('http_502')
    expect(described_class.no_ar?).to be(false)
    expect(described_class.estado).to include('motivo' => 'http_502')

    described_class.bateu!(nil)
    expect(described_class.no_ar?).to be(false)

    described_class.bateu!(nil)
    expect(described_class.no_ar?).to be(true)
  end

  it 'avisa a equipe da plataforma uma vez por queda, na passagem para fora' do
    rastreador = instance_double(ChatwootExceptionTracker, capture_exception: true)
    allow(ChatwootExceptionTracker).to receive(:new).and_return(rastreador)

    described_class.caiu!('timeout')
    3.times { described_class.bateu!('timeout') }
    described_class.caiu!('http_502')

    queda = having_attributes(class: described_class::PortaFora, message: '[porta] fora motivo=timeout')
    expect(ChatwootExceptionTracker).to have_received(:new).with(queda).once
  end

  it 'um batimento bom no meio zera a conta das falhas' do
    2.times { described_class.bateu!('timeout') }
    described_class.bateu!(nil)
    2.times { described_class.bateu!('timeout') }

    expect(described_class.no_ar?).to be(true)
  end

  it 'a ligação que a porta não atendeu derruba na hora, e só os batimentos bons a trazem de volta' do
    described_class.caiu!('timeout')
    expect(described_class.no_ar?).to be(false)

    described_class.bateu!(nil)
    expect(described_class.no_ar?).to be(false)
    described_class.bateu!(nil)
    expect(described_class.no_ar?).to be(true)
  end

  # O MockRedis dos testes não aborta o MULTI depois do WATCH: o aborto é simulado na gravação.
  it 'a ligação que derruba no meio de um batimento não some: o batimento lê de novo e refaz' do
    abortou = false
    allow(described_class).to receive(:gravar).and_wrap_original do |original, redis, novo|
      next original.call(redis, novo) if abortou

      abortou = true
      Redis::Alfred.set(described_class::CHAVE, { 'fora' => true, 'falhas' => 3, 'boas' => 0 }.to_json)
      nil
    end

    described_class.bateu!(nil)

    expect(described_class.estado).to include('fora' => true, 'boas' => 1)
  end

  it 'o estado vence: sem batimento, a porta não fica fora para sempre' do
    described_class.caiu!('timeout')

    expect(Redis::Alfred.ttl(described_class::CHAVE)).to be_between(1, described_class::VALIDADE)
  end
end
