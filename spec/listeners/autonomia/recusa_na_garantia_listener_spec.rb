require 'rails_helper'

# #3989: só a recusa do canal vai para o marco da pergunta dos supostos; a mensagem e o que sai para o canal não mudam.
describe Autonomia::RecusaNaGarantiaListener do
  let(:sim) { Autonomia::Agents::Tools::Native::SeguroGarantia::SimDoCliente }
  let(:message) { create(:message, message_type: :outgoing, status: :sent) }

  before { allow(sim).to receive(:recusa_do_canal) }

  def evento(nome, **dados)
    Events::Base.new(nome, Time.zone.now, message: message, **dados)
  end

  it 'grava só a mudança para recusada', :aggregate_failures do
    described_class.instance.message_updated(evento('message.updated', previous_changes: { 'status' => %w[sent delivered] }))
    expect(sim).not_to have_received(:recusa_do_canal)

    described_class.instance.message_updated(evento('message.updated', previous_changes: { 'status' => %w[sent failed] }))
    expect(sim).to have_received(:recusa_do_canal).with(message)
  end

  it 'a mensagem que já nasce recusada também', :aggregate_failures do
    described_class.instance.message_created(evento('message.created'))
    expect(sim).not_to have_received(:recusa_do_canal)

    message.update!(status: :failed)
    described_class.instance.message_created(evento('message.created'))
    expect(sim).to have_received(:recusa_do_canal).with(message)
  end
end
