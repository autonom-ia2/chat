require 'rails_helper'

RSpec.describe Autonomia::Agents::Tools::SeguradoraSemResposta do
  let(:conversa_id) { SecureRandom.random_number(1_000_000_000) + 1 }

  def desistiu?(acao: 'cotar', seguradora: 'akad', conversa: conversa_id)
    described_class.desistiu?(seguradora: seguradora, acao: acao, conversa_id: conversa)
  end

  it 'a primeira falha não é desistência; a segunda seguida é' do
    expect(desistiu?).to be(false)
    expect(desistiu?).to be(true)
  end

  it 'conta por seguradora, ação e conversa' do
    desistiu?

    expect(desistiu?(acao: 'emitir')).to be(false)
    expect(desistiu?(seguradora: 'justos')).to be(false)
    expect(desistiu?(conversa: conversa_id + 1)).to be(false)
  end

  it 'a contagem vale pela janela e some depois' do
    desistiu?
    chave = format(described_class::CHAVE, seguradora: 'akad', acao: 'cotar', conversa: conversa_id)

    expect(Redis::Alfred.ttl(chave)).to be_between(1, described_class::JANELA.to_i)
  end

  it 'sem conversa (Testar, Copiloto) ou sem Redis: vale a nota, como antes' do
    expect(desistiu?(conversa: nil)).to be(true)

    allow(Redis::Alfred).to receive(:incr).and_raise(Redis::CannotConnectError)
    expect(desistiu?).to be(true)
  end
end
