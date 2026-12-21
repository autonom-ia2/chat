require 'rails_helper'

RSpec.describe Autonomia::Agents::Tools::SeguradoraSemResposta do
  let(:conversa_id) { SecureRandom.random_number(1_000_000_000) + 1 }
  let(:recentes) { Autonomia::Agents::Tools::RecusasRecentes }

  it 'a primeira falha não é desistência; a segunda seguida é' do
    expect(described_class.desistiu?(conversa_id)).to be(false)
    expect(described_class.desistiu?(conversa_id)).to be(true)
  end

  it 'conta por conversa' do
    described_class.desistiu?(conversa_id)

    expect(described_class.desistiu?(conversa_id + 1)).to be(false)
  end

  it 'falha, a seguradora responde, falha de novo: a conta recomeçou, sem desistência' do
    described_class.desistiu?(conversa_id)
    described_class.respondeu(conversa_id)

    expect(described_class.desistiu?(conversa_id)).to be(false)
  end

  it 'a seguradora responde: a falha sai da lista da nota do encaminhamento, e as outras ficam' do
    recentes.anotar(conversa_id, 'indisponivel')
    recentes.anotar(conversa_id, 'busca_de_atividade_indisponivel')

    described_class.respondeu(conversa_id)

    expect(recentes.retirar(conversa_id)).to eq(%w[busca_de_atividade_indisponivel])
  end

  it 'a conta tem validade' do
    described_class.desistiu?(conversa_id)

    expect(Redis::Alfred.ttl(format(described_class::CHAVE, conversa: conversa_id))).to be_between(1, described_class::VALIDADE.to_i)
  end

  it 'sem conversa (Testar, Copiloto) ou sem Redis: vale a nota, como antes, e o zerar não levanta' do
    expect(described_class.desistiu?(nil)).to be(true)

    allow(Redis::Alfred).to receive(:incr).and_raise(Redis::CannotConnectError)
    allow(Redis::Alfred).to receive(:delete).and_raise(Redis::CannotConnectError)
    expect(described_class.desistiu?(conversa_id)).to be(true)
    expect(described_class.respondeu(conversa_id)).to be_nil
  end
end
