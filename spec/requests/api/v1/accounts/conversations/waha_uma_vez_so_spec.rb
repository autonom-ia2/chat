require 'rails_helper'

# #4259 — o conector manda de novo a mensagem que ficou sem resposta, com o mesmo id do WhatsApp: o painel devolve a que já existe.
RSpec.describe 'A mensagem do WhatsApp entra uma vez só', type: :request do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:conector) { create(:user, account: account, role: :administrator) }
  let(:canal) do
    create(:channel_api, account: account, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'account_token_owner_user_id' => conector.id })
  end
  let(:conversa) { create(:conversation, inbox: canal.inbox, account: account) }

  def mandar(onde: conversa, quem: conector, **dados)
    post "/api/v1/accounts/#{account.id}/conversations/#{onde.display_id}/messages",
         params: { content: 'Quero renovar', message_type: 'incoming', source_id: '3EB0AA', **dados },
         headers: quem.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    response.parsed_body
  end

  it 'a segunda entrega recebe a mesma mensagem, até noutra conversa do cliente, e nada mais acontece' do
    primeira = mandar
    outra = create(:conversation, inbox: canal.inbox, account: account, contact: conversa.contact, contact_inbox: conversa.contact_inbox)
    allow(Rails.configuration.dispatcher).to receive(:dispatch)

    segundas = [mandar(content: 'Quero renovar!'), mandar(onde: outra)]

    expect(segundas.map { |corpo| corpo.slice('id', 'conversation_id', 'source_id', 'content') })
      .to all(eq(primeira.slice('id', 'conversation_id', 'source_id', 'content')))
    expect(Message.where(inbox_id: canal.inbox.id, message_type: :incoming).count).to eq(1)
    expect(Rails.configuration.dispatcher).not_to have_received(:dispatch).with('message.created', any_args)
  end

  def com_foto
    foto = Rack::Test::UploadedFile.new(Rails.root.join('spec/assets/avatar.png'), 'image/png')
    post "/api/v1/accounts/#{account.id}/conversations/#{conversa.display_id}/messages",
         params: { message_type: 'incoming', source_id: '3EB0CC', attachments: [foto] }, headers: conector.create_new_auth_token
    Message.find(response.parsed_body['id'])
  end

  it 'a foto entra mesmo que só o aviso de que ela faltou já esteja no painel, e uma vez só' do
    aviso = create(:message, account: account, inbox: canal.inbox, conversation: conversa, message_type: :incoming, source_id: '3EB0CC',
                             content_attributes: { Waha::RichNative::Inbound::MediaFailed::KEY => { 'kind' => 'image' } })

    primeira = com_foto

    expect(primeira).not_to eq(aviso)
    expect(com_foto).to eq(primeira)
  end

  it 'a foto que o atendente apagou não volta na entrega repetida' do
    primeira = com_foto
    delete "/api/v1/accounts/#{account.id}/conversations/#{conversa.display_id}/messages/#{primeira.id}", headers: conector.create_new_auth_token

    expect(com_foto).to eq(primeira)
    expect(primeira.reload.attachments.count).to eq(0)
  end

  it 'quando o arquivo não subiu na primeira, a repetida completa a mesma mensagem' do
    primeira = com_foto
    blob = primeira.attachments.first.file.blob
    blob.service.delete(blob.key)

    expect(com_foto).to eq(primeira)
    expect(blob.service.exist?(blob.key)).to be(true)
    expect(primeira.reload.attachments.count).to eq(1)
  end

  it 'a mensagem igual com outro id, ou sem id, entra' do
    ids = [mandar, mandar(source_id: '3EB0BB'), mandar(source_id: nil), mandar(source_id: nil)].pluck('id')

    expect(ids.uniq.size).to eq(4)
  end

  it 'a de lista de transmissão, com o mesmo id para cada pessoa, entra em cada conversa' do
    outra_pessoa = create(:conversation, inbox: canal.inbox, account: account)

    expect(mandar(onde: outra_pessoa)['id']).not_to eq(mandar['id'])
  end

  it 'a que a equipe mandou pelo painel e já tem o id não vira outra quando o WhatsApp a devolve' do
    do_painel = create(:message, account: account, inbox: canal.inbox, conversation: conversa, message_type: :outgoing, source_id: '3EB0DD')

    expect(mandar(source_id: '3EB0DD', message_type: 'outgoing')['id']).to eq(do_painel.id)
  end

  it 'o mesmo id noutra caixa, ou mandado por quem não é o conector, segue como sempre' do
    outro_canal = create(:channel_api, account: account, webhook_url: 'https://waha.example/webhooks/chatwoot/def',
                                       additional_attributes: { 'provider' => 'waha', 'account_token_owner_user_id' => conector.id })
    noutra_caixa = create(:conversation, inbox: outro_canal.inbox, account: account)
    pessoa = create(:user, account: account, role: :administrator)

    ids = [mandar, mandar(onde: noutra_caixa), mandar(quem: pessoa)].pluck('id')

    expect(ids.uniq.size).to eq(3)
  end

  it 'a que veio do histórico também responde pela entrega ao vivo que chegou depois' do
    trazida = create(:message, account: account, inbox: canal.inbox, conversation: conversa, message_type: :incoming, source_id: '3EB0AA',
                               additional_attributes: { 'trazida_id' => 1 })

    expect(mandar['id']).to eq(trazida.id)
  end
end
