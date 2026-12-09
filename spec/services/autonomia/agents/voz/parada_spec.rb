require 'rails_helper'

# #3530 — a OpenAI recusou a saudação: a agente fica "parada" até uma saudação dar certo ou o prazo passar.
describe Autonomia::Agents::Voz::Parada do
  after { described_class.limpar(1) }

  it 'reconhece falta de crédito e chave recusada pelo erro da Realtime' do
    expect(described_class.motivo_do_erro({ 'code' => 'insufficient_quota' })).to eq('sem_credito')
    expect(described_class.motivo_do_erro({ 'type' => 'credit_balance_exhausted' })).to eq('sem_credito')
    expect(described_class.motivo_do_erro({ 'code' => 'invalid_api_key' })).to eq('chave_invalida')
  end

  it 'erro passageiro da OpenAI não para a agente' do
    expect(described_class.motivo_do_erro({ 'code' => 'server_error' })).to be_nil
    expect(described_class.motivo_do_erro(nil)).to be_nil
  end

  it 'guarda o motivo da conta até limpar' do
    described_class.marcar(1, 'sem_credito')
    expect(described_class.motivo(1)).to eq('sem_credito')

    described_class.limpar(1)
    expect(described_class.motivo(1)).to be_nil
  end
end
