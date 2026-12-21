require 'rails_helper'

RSpec.describe Autonomia::Agents::Tools::SeguradoraSemResposta do
  let(:conversa_id) { SecureRandom.random_number(1_000_000_000) + 1 }

  it 'a primeira falha não é desistência; a segunda é' do
    expect(described_class.desistiu?(conversa_id)).to be(false)
    expect(described_class.desistiu?(conversa_id)).to be(true)
  end

  it 'conta por conversa' do
    described_class.desistiu?(conversa_id)

    expect(described_class.desistiu?(conversa_id + 1)).to be(false)
  end

  it 'a janela abre na primeira falha e não se estende nas seguintes' do
    chave = format(described_class::CHAVE, conversa: conversa_id)
    described_class.desistiu?(conversa_id)
    Redis::Alfred.expire(chave, 5)
    described_class.desistiu?(conversa_id)

    expect(Redis::Alfred.ttl(chave)).to be_between(1, 5)
  end

  it 'passada a janela, a falha nova conta como a primeira' do
    described_class.desistiu?(conversa_id)
    Redis::Alfred.delete(format(described_class::CHAVE, conversa: conversa_id))

    expect(described_class.desistiu?(conversa_id)).to be(false)
  end

  it 'sem conversa (Testar, Copiloto): vale a nota, como antes' do
    expect(described_class.desistiu?(nil)).to be(true)
  end

  [Redis::CannotConnectError, ConnectionPool::TimeoutError].each do |erro|
    it "Redis fora (#{erro}): vale a nota, sem levantar" do
      allow(Redis::Alfred).to receive(:incr).and_raise(erro)

      expect(described_class.desistiu?(conversa_id)).to be(true)
    end
  end
end
