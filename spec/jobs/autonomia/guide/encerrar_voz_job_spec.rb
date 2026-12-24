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
    # Criada antes: ali dentro rodariam também os jobs da pessoa nova, como o que busca a foto dela na internet.
    id = sessao.id
    perform_enqueued_jobs { described_class.perform_later(id) }

    expect(fim).to have_received(:segundos).exactly(3).times
    expect(sessao.reload.status).to eq('encerrada')
    expect(cobrancas.count).to eq(1)
  end

  it 'não fecha sem o registro do custo, e a próxima tentativa usa o tempo real já lido', :aggregate_failures do
    allow(fim).to receive(:segundos).and_return(60)
    allow(Crm::Ai::UsageRecorder).to receive(:record).and_return(nil)
    expect { described_class.perform_now(sessao.id) }.to raise_error(Autonomia::Guide::Voz::Encerramento::NaoCobrou)
    expect(sessao.reload.status).to eq('encerrando')

    allow(Crm::Ai::UsageRecorder).to receive(:record).and_call_original
    described_class.perform_now(sessao.id)
    expect(sessao.reload).to have_attributes(status: 'encerrada', segundos: 60)
    expect(fim).to have_received(:segundos).once
  end

  it 'deixa com o processo que já está encerrando, sem estimar nem cobrar', :aggregate_failures do
    allow(fim).to receive(:segundos).and_return(60)
    Redis::LockManager.new.with_lock("autonomia:guide:voz:#{sessao.id}", 30.seconds) do
      expect { described_class.perform_now(sessao.id) }.not_to have_enqueued_job(described_class)
      Autonomia::Guide::Voz::Encerramento.new(sessao).desistir
    end
    expect(fim).not_to have_received(:segundos)
    expect(sessao.reload).to have_attributes(status: 'encerrando', segundos: 0)
    expect(cobrancas.count).to eq(0)

    # O outro processo caiu: a varredura volta a ela e cobra o tempo real.
    sessao.update!(batimento_em: 2.minutes.ago)
    perform_enqueued_jobs { Autonomia::Guide::VozesVigiaJob.perform_now }
    expect(sessao.reload).to have_attributes(status: 'encerrada', segundos: 60)
    expect(cobrancas.count).to eq(1)
  end

  it 'não mexe na voz que está aberta', :aggregate_failures do
    allow(fim).to receive(:segundos)
    sessao.update!(status: 'aberta')
    described_class.perform_now(sessao.id)

    expect(fim).not_to have_received(:segundos)
    expect(sessao.reload.status).to eq('aberta')
  end

  it 'a pessoa excluída no meio da voz deixa o custo na conta', :aggregate_failures do
    sessao.update!(status: 'aberta', motivo: nil)
    # Nem um encerramento em andamento, que perderia a linha ao terminar, deixa a conta sem o custo.
    Redis::LockManager.new.with_lock("autonomia:guide:voz:#{sessao.id}", 30.seconds) { user.reload.destroy! }

    expect(Autonomia::Guide::SessaoDeVoz.exists?(sessao.id)).to be(false)
    expect(cobrancas.count).to eq(1)
    expect(cobrancas.first.cost_estimate).to be_positive
  end

  it 'cobra o mínimo, e não o relógio, quando a OpenAI diz menos de um segundo' do
    allow(fim).to receive(:segundos).and_return(0.4)
    described_class.perform_now(sessao.id)

    expect(sessao.reload.segundos).to eq(15)
  end

  it 'cobra o mínimo de 15 s' do
    allow(fim).to receive(:segundos).and_return(3)
    described_class.perform_now(sessao.id)

    expect(sessao.reload.segundos).to eq(15)
  end
end
