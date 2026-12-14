require 'rails_helper'

describe Waha::MarcacaoRecebidaJob do
  let(:message) { create(:message) }
  let(:servico) { instance_double(Waha::MarcacaoRecebida, gravar: nil) }

  before { allow(Waha::MarcacaoRecebida).to receive(:new).and_return(servico) }

  it 'grava o nome na mensagem; apagada, nada' do
    described_class.perform_now(message.id)
    described_class.perform_now(0)

    expect(Waha::MarcacaoRecebida).to have_received(:new).once.with(message)
    expect(servico).to have_received(:gravar).once
  end

  it 'sem vaga, espera a busca da outra mensagem e desiste depois de 4 vezes' do
    allow(servico).to receive(:gravar).and_raise(Waha::MarcacaoRecebida::SemVaga)

    perform_enqueued_jobs(only: described_class) { described_class.perform_later(message.id) }

    expect(servico).to have_received(:gravar).exactly(4).times
  end
end
