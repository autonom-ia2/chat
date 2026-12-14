require 'rails_helper'

describe Waha::NomeDoContatoJob do
  let(:account) { create(:account) }
  let(:inbox) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1' }).inbox }
  let(:contact) { create(:contact, account: account, name: '+5511900000001', phone_number: '+5511900000001') }
  let(:servico) { instance_double(Waha::NomeDoContato, perform: nil) }

  before { allow(Waha::NomeDoContato).to receive(:new).and_return(servico) }

  it 'busca o nome do contato na caixa' do
    described_class.perform_now(contact.id, inbox.id)

    expect(Waha::NomeDoContato).to have_received(:new).with(contact: contact, inbox: inbox)
    expect(servico).to have_received(:perform)
  end

  it 'contato apagado ou de outra conta: nada' do
    described_class.perform_now(0, inbox.id)
    described_class.perform_now(create(:contact).id, inbox.id)

    expect(Waha::NomeDoContato).not_to have_received(:new)
  end

  [Waha::NomeDoContato::SemVaga, Waha::NomeDoContato::SemResposta].each do |erro|
    it "#{erro.name} volta para a fila" do
      allow(servico).to receive(:perform).and_raise(erro)

      expect { described_class.perform_now(contact.id, inbox.id) }.to have_enqueued_job(described_class).with(contact.id, inbox.id)
    end
  end
end
