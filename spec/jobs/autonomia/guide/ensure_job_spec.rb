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

  it 'falhou em todas: avisa a equipe uma vez, antes de 10 minutos', :aggregate_failures do
    allow(Autonomia::Guide::Seed).to receive(:preparar!).and_raise(erro)

    inicio = Time.current
    rodar

    expect(Autonomia::Guide::Seed).to have_received(:preparar!).exactly(4).times
    expect(rastreador).to have_received(:capture_exception).once
    esperas = 3 * 90.seconds * 1.15
    expect(inicio + esperas).to be < inicio + 10.minutes
  end

  it 'sem crédito na conta não é defeito da plataforma: fica no log' do
    allow(Autonomia::Guide::Seed).to receive(:preparar!)
      .and_raise(Autonomia::Agents::EmbeddingService::EmbeddingError, Autonomia::Agents::EmbeddingService::SEM_CREDITO)

    rodar

    expect(rastreador).not_to have_received(:capture_exception)
  end
end
