require 'rails_helper'

# O fim da conversa por voz (#4086): cobra uma vez só, pelo tempo que o servidor sabe.
RSpec.describe Autonomia::Guide::EncerrarVozJob do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }
  let(:fim) { instance_double(Autonomia::Guide::Voz::FimDaSessao) }
  let(:sessao) do
    Autonomia::Guide::SessaoDeVoz.create!(account: account, user: user, sessao_id: 'live_1', modelo: 'gpt-live-1.2', origem_da_chave: 'hook',
                                          status: 'encerrando', motivo: 'pessoa', batimento_em: Time.current, created_at: 100.seconds.ago)
  end

  before { allow(Autonomia::Guide::Voz::FimDaSessao).to receive(:new).and_return(fim) }

  def cobrancas = Crm::AiUsageEvent.where(account_id: account.id, feature: 'guia_voz')

  it 'grava os segundos da OpenAI e cobra uma vez só, mesmo chamado de novo', :aggregate_failures do
    allow(fim).to receive(:segundos).and_return(60)
    2.times { described_class.perform_now(sessao.id) }

    expect(sessao.reload).to have_attributes(status: 'encerrada', segundos: 60, custo: BigDecimal('0.05'))
    expect(cobrancas.pluck(:cost_estimate).map(&:to_f)).to eq([0.05])
  end

  it 'não cobra de novo quando dois processos leram a sessão antes do fim' do
    allow(fim).to receive(:segundos).and_return(60)
    lidas = Array.new(2) { Autonomia::Guide::SessaoDeVoz.find(sessao.id) }
    lidas.each { |lida| Autonomia::Guide::Voz::Encerramento.new(lida).perform }

    expect(cobrancas.count).to eq(1)
  end

  it 'conta até 30 s depois do último batimento quando a sessão já sumiu da OpenAI' do
    allow(fim).to receive(:segundos).and_return(nil)
    sessao.update!(batimento_em: 60.seconds.ago)
    described_class.perform_now(sessao.id)

    expect(sessao.reload.segundos).to be_between(69, 71)
  end

  it 'tenta três vezes e fecha pelo relógio quando a OpenAI não responde', :aggregate_failures do
    allow(fim).to receive(:segundos).and_raise(Autonomia::Guide::Voz::FimDaSessao::Falhou, 'fora')
    perform_enqueued_jobs { described_class.perform_later(sessao.id) }

    expect(fim).to have_received(:segundos).exactly(3).times
    expect(sessao.reload.status).to eq('encerrada')
    expect(cobrancas.count).to eq(1)
  end

  it 'cobra o mínimo de 15 s' do
    allow(fim).to receive(:segundos).and_return(3)
    described_class.perform_now(sessao.id)

    expect(sessao.reload.segundos).to eq(15)
  end
end
