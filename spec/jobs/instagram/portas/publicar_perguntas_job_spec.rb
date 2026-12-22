require 'rails_helper'

RSpec.describe Instagram::Portas::PublicarPerguntasJob do
  let(:account) { create(:account) }
  let(:porta) { create(:instagram_porta, account: account, estado: 'publicando', perguntas: ['Tem vaga?']) }

  def publicacao(terminou)
    allow(Instagram::Portas::Publicacao).to receive(:new).and_return(instance_double(Instagram::Portas::Publicacao, call: terminou))
  end

  before { account.enable_features!('instagram_portas_de_entrada') }

  it 'tenta de novo sozinho, cada vez mais tarde, e para depois da última espera', :aggregate_failures do
    publicacao(false)

    expect { described_class.perform_now(porta.id) }
      .to have_enqueued_job(described_class).with(porta.id, tentativa: 1).at(a_value_within(5.seconds).of(1.minute.from_now))
    expect { described_class.perform_now(porta.id, tentativa: described_class::ESPERAS.size) }.not_to have_enqueued_job(described_class)
  end

  it 'terminou, sem outra tentativa' do
    publicacao(true)

    expect { described_class.perform_now(porta.id) }.not_to have_enqueued_job(described_class)
  end

  it 'o dono publicou de novo: as tentativas da publicação anterior param', :aggregate_failures do
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    publicacao(false)
    anterior = Instagram::Portas::Perguntas.nova_vez(porta.id)
    atual = Instagram::Portas::Perguntas.nova_vez(porta.id)

    expect { described_class.perform_now(porta.id, tentativa: 1, vez: anterior) }.not_to have_enqueued_job(described_class)
    expect(Instagram::Portas::Publicacao).not_to have_received(:new)
    expect { described_class.perform_now(porta.id, vez: atual) }
      .to have_enqueued_job(described_class).with(porta.id, tentativa: 1, vez: atual)
  end

  it 'com a flag desligada ou a porta apagada, não faz nada', :aggregate_failures do
    publicacao(true)
    account.disable_features!('instagram_portas_de_entrada')

    described_class.perform_now(porta.id)
    described_class.perform_now(0)

    expect(Instagram::Portas::Publicacao).not_to have_received(:new)
  end
end
