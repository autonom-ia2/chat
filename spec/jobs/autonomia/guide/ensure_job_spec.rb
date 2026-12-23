require 'rails_helper'

# O preparo do manual do Guia tenta de novo sozinho e avisa em até 10 minutos (#4082, termo 1.6).
RSpec.describe Autonomia::Guide::EnsureJob do
  include ActiveJob::TestHelper

  let(:conta) { create(:account) }
  let(:erro) { Autonomia::Agents::EmbeddingService::EmbeddingError.new('rede') }
  let(:rastreador) { instance_double(ChatwootExceptionTracker, capture_exception: nil) }

  before { allow(ChatwootExceptionTracker).to receive(:new).and_return(rastreador) }

  def rodar
    perform_enqueued_jobs { described_class.perform_later(conta.id) }
  end

  it 'falhou uma vez: tenta de novo e não avisa ninguém', :aggregate_failures do
    vezes = 0
    allow(Autonomia::Guide::Seed).to receive(:preparar!) do
      vezes += 1
      raise erro if vezes == 1
    end

    rodar

    expect(vezes).to eq(2)
    expect(rastreador).not_to have_received(:capture_exception)
  end

  it 'falhou em todas: avisa a equipe uma vez', :aggregate_failures do
    allow(Autonomia::Guide::Seed).to receive(:preparar!).and_raise(erro)

    rodar

    expect(Autonomia::Guide::Seed).to have_received(:preparar!).exactly(4).times
    expect(rastreador).to have_received(:capture_exception).once
  end

  it 'o aviso sai em até 10 minutos, mesmo com a OpenAI lenta em todos os lotes' do
    fluxos = File.read(Autonomia::Guide::Seed::KB_PATH).lines.count { |linha| linha.start_with?('### ') }
    lotes = (fluxos / Autonomia::Agents::EmbeddingService::EMBED_BATCH_SIZE.to_f).ceil
    preparos = described_class::TENTATIVAS * lotes * Autonomia::Guide::ManualGravado::PRAZO_DO_LOTE
    esperas = (described_class::TENTATIVAS - 1) * described_class::ESPERA.to_i * (1 + described_class.retry_jitter)

    expect(preparos + esperas).to be < 10.minutes.to_i
  end

  it 'com a chave da instalação recusada, quem precisa saber é a equipe' do
    create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'x')
    allow(Autonomia::Guide::MotivoDaIa).to receive(:do_erro).and_return(Autonomia::Guide::MotivoDaIa::CHAVE_INVALIDA)
    allow(Autonomia::Guide::Seed).to receive(:preparar!).and_raise(erro)

    rodar

    expect(rastreador).to have_received(:capture_exception).once
  end

  it 'sem crédito na conta não é defeito da plataforma: fica no log' do
    allow(Crm::Ai::CredentialResolver).to receive(:new)
      .and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'x', source: :hook }))
    allow(Autonomia::Guide::Seed).to receive(:preparar!)
      .and_raise(Autonomia::Agents::EmbeddingService::EmbeddingError, Autonomia::Agents::EmbeddingService::SEM_CREDITO)

    rodar

    expect(rastreador).not_to have_received(:capture_exception)
  end
end
