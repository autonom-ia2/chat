require 'rails_helper'

RSpec.describe Instagram::PerfilDaPessoaJob do
  let(:channel) { create(:channel_instagram, instagram_id: '17841400000000001') }
  let!(:contact_inbox) { create(:contact_inbox, inbox: channel.inbox, source_id: 'igsid-1') }

  it 'com a Meta fora do ar, tenta três vezes e desiste sem erro', :aggregate_failures do
    leitura = stub_request(:get, 'https://graph.instagram.com/v22.0/igsid-1').with(query: hash_including({})).to_return(status: 503, body: '')

    expect { perform_enqueued_jobs(only: described_class) { described_class.perform_later(contact_inbox.id) } }.not_to raise_error
    expect(leitura).to have_been_requested.times(3)
  end

  it 'com o contato apagado no caminho, não faz nada' do
    expect { described_class.perform_now(0) }.not_to raise_error
  end
end
