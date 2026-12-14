require 'rails_helper'

# #3331 — a caixa de WhatsApp criada por convite segue a permissão de grupos da conta, como a criada na tela.
RSpec.describe Autonomia::Sso::InvitationInboxes do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, role: :agent) }
  let(:client) { instance_double(Waha::Client, create_session: nil, delete_app: nil, delete_session: nil) }
  let(:invitation) { { 'create_whatsapp_api_inbox' => true, 'whatsapp_api_phone' => '5511999999999', 'invited_by_user_id' => user.id } }

  before do
    allow(Waha::Client).to receive(:new).and_return(client)
    allow(client).to receive(:get_session).and_raise(Waha::Client::NotFound.new('404', status: 404))
  end

  around do |example|
    with_modified_env(WAHA_API_URL: 'https://waha.example', WAHA_API_KEY: 'chave', WAHA_IGNORE_GROUPS: nil,
                      CHATWOOT_BASE_URL: 'https://chat.example') { example.run }
  end

  it 'nasce com grupos ligados na conta autorizada' do
    Waha::GruposDaConta.ligar!(account)

    inbox = described_class.new(account, invitation, user).apply!

    expect(inbox.members).to include(user)
    expect(client).to have_received(:create_session)
      .with('5511999999999', start: true, apps: anything, config: { ignore: hash_including(groups: false, status: true) })
  end

  it 'nasce com grupos desligados na conta sem a permissão' do
    described_class.new(account, invitation, user).apply!

    expect(client).to have_received(:create_session)
      .with('5511999999999', start: true, apps: anything, config: { ignore: hash_including(groups: true, status: true) })
  end
end
