require 'rails_helper'

# #3770: o motivo da recusa do modelo, lido na Meta pela MetaLookup.
describe Whatsapp::Templates::MotivoDaRecusa do
  let(:channel) { instance_double(Channel::Whatsapp) }
  let(:lookup) { instance_double(Whatsapp::Templates::MetaLookup) }

  before do
    allow(Whatsapp::Templates::MetaLookup).to receive(:new).with(channel: channel, name: 'pesquisa_7').and_return(lookup)
  end

  def motivo
    described_class.de(channel: channel, name: 'pesquisa_7', id: '123')
  end

  it 'devolve o motivo do modelo com o mesmo id' do
    allow(lookup).to receive(:templates).and_return(
      [{ 'id' => '999', 'rejected_reason' => 'SCAM' }, { 'id' => '123', 'rejected_reason' => 'PROMOTIONAL' }]
    )

    expect(motivo).to eq('PROMOTIONAL')
  end

  it 'sem motivo (NONE, vazio ou campo recusado pela Meta): nil' do
    [[{ 'id' => '123', 'rejected_reason' => 'NONE' }], [{ 'id' => '123', 'rejected_reason' => '' }], [{ 'name' => 'pesquisa_7' }]]
      .each do |resposta|
        allow(lookup).to receive(:templates).and_return(resposta)
        expect(motivo).to be_nil
      end
  end

  it 'a Meta não respondeu: nil' do
    allow(lookup).to receive(:templates).and_return(nil)

    expect(motivo).to be_nil
  end
end
