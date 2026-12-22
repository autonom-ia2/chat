require 'rails_helper'

RSpec.describe Instagram::Portas::ConferirPerguntasJob do
  let(:account) { create(:account) }
  let(:conferencia) { instance_double(Instagram::Portas::Perguntas, conferir!: 'ok') }

  before do
    account.enable_features!('instagram_portas_de_entrada')
    allow(Instagram::Portas::Perguntas).to receive(:new).and_return(conferencia)
  end

  it 'confere as publicadas das contas com a flag, uma por job', :aggregate_failures do
    publicada = create(:instagram_porta, account: account, estado: 'publicada', perguntas: ['Tem vaga?'])
    create(:instagram_porta, account: account)
    sem_flag = create(:instagram_porta, estado: 'publicada', perguntas: ['Tem vaga?'])

    expect { described_class.perform_now }.to have_enqueued_job(described_class).with(publicada.id).once
    described_class.perform_now(sem_flag.id)
    expect(conferencia).not_to have_received(:conferir!)
    described_class.perform_now(publicada.id)
    expect(conferencia).to have_received(:conferir!).once
  end
end
