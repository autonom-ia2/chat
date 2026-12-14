require 'rails_helper'

# #3509: a trava curta do Ligar (Redis), para duas abas ou dois atendentes não passarem juntos.
describe Waha::Ligacoes::Trava do
  let(:chave) { "waha:ligacao:teste:#{SecureRandom.hex(4)}" }

  after { Redis::Alfred.delete(chave) }

  it 'roda o bloco, devolve o resultado dele e solta a trava no fim' do
    expect(described_class.tentar(chave, 10) { :feito }).to eq(:feito)
    expect(Redis::Alfred.get(chave)).to be_nil
  end

  it 'com a trava de outro, não roda o bloco' do
    Redis::Alfred.set(chave, 'outro', nx: true, ex: 10)
    rodou = false

    expect(described_class.tentar(chave, 10) { rodou = true }).to eq(described_class::OCUPADA)
    expect(rodou).to be(false)
    expect(Redis::Alfred.get(chave)).to eq('outro')
  end

  it 'solta a trava mesmo quando o bloco levanta, e nunca solta a de outro' do
    expect { described_class.tentar(chave, 10) { raise ArgumentError } }.to raise_error(ArgumentError)
    expect(Redis::Alfred.get(chave)).to be_nil

    described_class.tentar(chave, 10) do
      Redis::Alfred.delete(chave)
      Redis::Alfred.set(chave, 'outro', nx: true, ex: 10)
    end
    expect(Redis::Alfred.get(chave)).to eq('outro')
  end

  it 'esperar: aguarda a vez enquanto a outra trava dura e roda depois' do
    Redis::Alfred.set(chave, 'outro', nx: true, ex: 10)
    allow(described_class).to receive(:sleep) { Redis::Alfred.delete(chave) }

    expect(described_class.esperar(chave) { :feito }).to eq(:feito)
    expect(described_class).to have_received(:sleep).once
  end
end
