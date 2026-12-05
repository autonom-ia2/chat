require 'rails_helper'

# #3407 frente D: a caixa foi apagada com o motor fora. A limpeza vem depois, quando ele responde.
RSpec.describe Waha::LimparCaixaApagadaJob do
  let(:client) { instance_double(Waha::Client, delete_app: true, delete_session: true) }
  let(:account) { create(:account) }
  let(:atributos) { { 'provider' => 'waha', 'session' => '5511999999999', 'app_id' => 'app_chatwoot' } }
  let(:identifier) { 'caixa-apagada' }

  def conector(id, account_id, inbox_identifier)
    { 'id' => id, 'session' => '5511999999999', 'app' => 'chatwoot', 'enabled' => true,
      'config' => { 'url' => 'https://painel.example', 'accountId' => account_id, 'inboxIdentifier' => inbox_identifier } }
  end

  before do
    allow(Waha::Client).to receive(:new).and_return(client)
    allow(client).to receive(:list_apps).with('5511999999999').and_return([conector('app_chatwoot', account.id, identifier)])
    WhatsappProxy::Assignment.create!(session_name: '5511999999999', account_id: account.id, pool: 'datacenter',
                                      webshare_proxy_id: '1', proxy_address: '10.0.0.1', proxy_port: 6000, assigned_at: Time.current)
  end

  it 'removes the connector of the deleted inbox, the session and the IP reservation' do
    described_class.perform_now(account.id, identifier, atributos)

    expect(client).to have_received(:delete_app).with('app_chatwoot')
    expect(client).to have_received(:delete_session).with('5511999999999')
    expect(WhatsappProxy::Assignment.count).to eq(0)
  end

  it 'keeps the session when an inbox took the number meanwhile' do
    nova = create(:channel_api, account: account, additional_attributes: atributos.merge('app_id' => 'app_novo'))
    allow(client).to receive(:list_apps).and_return([conector('app_chatwoot', account.id, identifier),
                                                     conector('app_novo', account.id, nova.identifier)])

    described_class.perform_now(account.id, identifier, atributos)

    expect(client).to have_received(:delete_app).with('app_chatwoot')
    expect(client).not_to have_received(:delete_app).with('app_novo')
    expect(client).not_to have_received(:delete_session)
  end

  it 'leaves everything when the inbox still exists (the delete was rolled back)' do
    create(:channel_api, account: account, identifier: identifier, additional_attributes: atributos)

    described_class.perform_now(account.id, identifier, atributos)

    expect(client).not_to have_received(:delete_app)
    expect(client).not_to have_received(:delete_session)
  end

  it 'tries again later while the engine does not answer' do
    allow(client).to receive(:list_apps).and_raise(Waha::Client::Error.new('timeout', status: nil))

    expect { described_class.perform_now(account.id, identifier, atributos) }.to have_enqueued_job(described_class)
    expect(client).not_to have_received(:delete_session)
  end
end
