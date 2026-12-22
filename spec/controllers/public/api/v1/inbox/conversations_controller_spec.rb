require 'rails_helper'

RSpec.describe 'Public Inbox Contact Conversations API', type: :request do
  let!(:api_channel) { create(:channel_api) }
  let!(:contact) { create(:contact) }
  let!(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: api_channel.inbox) }

  describe 'GET /public/api/v1/inboxes/{identifier}/contact/{source_id}/conversations' do
    it 'return the conversations for that contact' do
      create(:conversation, contact_inbox: contact_inbox)
      get "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations"

      expect(response).to have_http_status(:success)
      data = response.parsed_body
      expect(data.length).to eq 1
      expect(data.first['uuid']).to eq contact_inbox.conversations.first.uuid
    end

    it 'return the conversations when hmac_verified is true' do
      contact_inbox.update(hmac_verified: true)
      create(:conversation, contact: contact)
      get "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations"

      expect(response).to have_http_status(:success)
      data = response.parsed_body
      expect(data.length).to eq 1
      expect(data.first['uuid']).to eq contact.conversations.first.uuid
    end

    it 'does not return any private or activity message' do
      conversation = create(:conversation, contact_inbox: contact_inbox)
      create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation, content: 'message-1')
      create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation, content: 'message-2')
      create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation, content: 'private-message-1',
                       private: true)
      create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation, content: 'activity-message-1',
                       message_type: :activity)

      get "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations"

      expect(response).to have_http_status(:success)
      data = response.parsed_body
      expect(data.length).to eq 1
      expect(data.first['messages'].length).to eq 2
      expect(data.first['messages'].pluck('content')).not_to include('private-message-1')
      expect(data.first['messages'].pluck('message_type')).not_to include('activity')
    end
  end

  describe 'GET /public/api/v1/inboxes/{identifier}/contact/{source_id}/conversations/{conversation_id}' do
    it 'returns the conversation that the contact has access to' do
      conversation = create(:conversation, contact_inbox: contact_inbox)
      create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation, content: 'message-1')
      create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation, content: 'message-2')

      get "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations/#{conversation.display_id}"

      expect(response).to have_http_status(:success)
      data = response.parsed_body
      expect(data['id']).to eq(conversation.display_id)
      expect(data['messages']).to be_a(Array)
      expect(data['messages'].length).to eq(conversation.messages.count)
      expect(data['messages'].pluck('content')).to include(conversation.messages.first.content)
    end
  end

  # #4009
  it 'a resposta pública não traz a relação, e o resto do contato segue igual', :aggregate_failures do
    contact.account.enable_features!('contato_relacao', 'agente_sabe_quem_fala')
    contact.update!(relacao: :proxima, relacao_marcada_em: Time.current, relacao_marcada_por_id: create(:user, account: contact.account).id)
    conversation = create(:conversation, contact_inbox: contact_inbox, contact: contact)
    create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation, sender: contact)
    base = "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations"
    esperado = contact.reload.as_json.except('relacao', 'relacao_marcada_em', 'relacao_marcada_por_id')

    get base
    lista = response.parsed_body.sole
    get "#{base}/#{conversation.display_id}"

    [lista, response.parsed_body].each do |resposta|
      expect(resposta['contact']).to eq(esperado)
      # A caixa também manda mensagens automáticas, sem remetente.
      remetentes = resposta['messages'].filter_map { |mensagem| mensagem['sender'] }
      expect(remetentes.pluck('id')).to eq([contact.id])
      expect(remetentes.flat_map(&:keys) & %w[relacao relacao_marcada_em relacao_marcada_por_id]).to be_empty
    end
  end

  describe 'POST /public/api/v1/inboxes/{identifier}/contact/{source_id}/conversations/{conversation_id}/toggle_status' do
    it 'resolves the conversation' do
      conversation = create(:conversation, contact_inbox: contact_inbox)
      display_id = conversation.display_id

      post "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations/#{display_id}/toggle_status"

      expect(response).to have_http_status(:success)
      expect(conversation.reload).to be_resolved
    end

    it 'does not resolve a conversation that is already resolved' do
      conversation = create(:conversation, contact_inbox: contact_inbox, status: :resolved)
      display_id = conversation.display_id

      post "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations/#{display_id}/toggle_status"

      expect(response).to have_http_status(:success)
      expect(Conversation.where(id: conversation.id, status: :resolved).count).to eq(1)
    end
  end

  describe 'POST /public/api/v1/inboxes/{identifier}/contact/{source_id}/conversations' do
    it 'creates a conversation for that contact' do
      post "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations"

      expect(response).to have_http_status(:success)
      data = response.parsed_body
      expect(data['id']).not_to be_nil
    end

    it 'creates a conversation with custom attributes but prevents other attributes' do
      post "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations",
           params: { custom_attributes: { 'test' => 'test' }, additional_attributes: { 'test' => 'test' } }

      expect(response).to have_http_status(:success)
      data = response.parsed_body
      conversation = api_channel.inbox.conversations.find_by(display_id: data['id'])
      expect(conversation.custom_attributes).to eq('test' => 'test')
      expect(conversation.additional_attributes).to be_empty
    end
  end

  describe 'POST /public/api/v1/inboxes/{identifier}/contact/{source_id}/conversations/{conversation_id}/toggle_typing' do
    let!(:conversation) { create(:conversation, contact_inbox: contact_inbox, contact: contact) }
    let(:toggle_typing_path) do
      "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations/#{conversation.display_id}/toggle_typing"
    end

    it 'dispatches the correct typing status' do
      allow(Rails.configuration.dispatcher).to receive(:dispatch)
      post toggle_typing_path, params: { typing_status: 'on' }

      expect(response).to have_http_status(:success)
      expect(Rails.configuration.dispatcher).to have_received(:dispatch)
        .with(Conversation::CONVERSATION_TYPING_ON, kind_of(Time), { conversation: conversation, user: contact })
    end
  end

  describe 'POST /public/api/v1/inboxes/{identifier}/contact/{source_id}/conversations/{conversation_id}/update_last_seen' do
    let!(:conversation) { create(:conversation, contact_inbox: contact_inbox, contact: contact) }
    let(:update_last_seen_path) do
      "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations/#{conversation.display_id}/update_last_seen"
    end

    it 'updates the last seen of the conversation contact' do
      current_time = DateTime.now.utc
      allow(DateTime).to receive(:now).and_return(current_time)
      contact_last_seen_at = conversation.contact_last_seen_at
      expect(Conversations::UpdateMessageStatusJob).to receive(:perform_later).with(conversation.id, current_time)
      post update_last_seen_path

      expect(response).to have_http_status(:success)
      expect(conversation.reload.contact_last_seen_at).not_to eq contact_last_seen_at
    end
  end

  context 'when the inbox requires HMAC' do
    let(:contact) { create(:contact, account: api_channel.account, identifier: 'contact-identifier') }
    let!(:conversation) { create(:conversation, contact_inbox: contact_inbox, contact: contact) }
    let(:conversations_path) { "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations" }
    let(:identifier_hash) { OpenSSL::HMAC.hexdigest('sha256', api_channel.hmac_token, contact.identifier) }

    before { api_channel.update!(hmac_mandatory: true) }

    it 'rejects requests without an identifier hash' do
      get conversations_path

      expect(response).to have_http_status(:unauthorized)
    end

    it 'rejects a hash computed for a different identifier' do
      other_hash = OpenSSL::HMAC.hexdigest('sha256', api_channel.hmac_token, 'other-identifier')

      post "#{conversations_path}/#{conversation.display_id}/toggle_status",
           params: { identifier: 'other-identifier', identifier_hash: other_hash }

      expect(response).to have_http_status(:unauthorized)
      expect(conversation.reload).to be_open
    end

    it 'rejects requests for a contact without an identifier' do
      contact.update!(identifier: nil)

      expect do
        post conversations_path, params: { identifier_hash: OpenSSL::HMAC.hexdigest('sha256', api_channel.hmac_token, '') }
      end.not_to change(Conversation, :count)

      expect(response).to have_http_status(:unauthorized)
    end

    it 'allows requests with the identifier hash of the contact' do
      get conversations_path, params: { identifier: contact.identifier, identifier_hash: identifier_hash }

      expect(response).to have_http_status(:success)
      expect(response.parsed_body.pluck('id')).to eq([conversation.display_id])
    end

    it 'allows requests with the identifier hash of the contact and no identifier' do
      get conversations_path, params: { identifier_hash: identifier_hash }

      expect(response).to have_http_status(:success)
      expect(response.parsed_body.pluck('id')).to eq([conversation.display_id])
    end
  end

  # #3595: o motor do WhatsApp chamava o POST em laço, e cada pedido renderizava a conversa inteira com N+1 (conversa, anexos,
  # caixa e quem mandou de cada mensagem). O trabalho no banco não pode crescer com o número de mensagens, e a resposta não muda.
  describe 'conversa com muitas mensagens (#3595)' do
    let(:conversation) { create(:conversation, contact_inbox: contact_inbox, inbox: api_channel.inbox, account: api_channel.account) }
    let(:base) { "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations" }

    # Cada mensagem com um remetente próprio (pessoa da equipe ou o contato) e um anexo, para o N+1 aparecer em todos os caminhos.
    def mensagens!(quantas)
      quantas.times do |i|
        de_quem = if i.even?
                    { sender: contact, message_type: :incoming }
                  else
                    { sender: create(:user, account: api_channel.account), message_type: :outgoing }
                  end
        mensagem = create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation, **de_quem)
        anexo = mensagem.attachments.new(account_id: conversation.account_id, file_type: :file)
        anexo.file.attach(io: Rails.root.join('spec/assets/sample.pdf').open, filename: "f#{i}.pdf", content_type: 'application/pdf',
                          identify: false)
        anexo.save!
      end
    end

    # Conta também as consultas que o cache do pedido respondeu: elas são o trabalho por mensagem que o preload tira. Guarda o
    # nome de cada uma (`User Load`, `AccountUser Load`...) para a falha dizer qual consulta cresceu com as mensagens.
    def consultas(&)
      feitas = []
      contar = lambda do |*, dados|
        next if %w[SCHEMA TRANSACTION].include?(dados[:name])

        feitas << "#{dados[:name].presence || dados[:sql].to_s.first(60)}#{' (cache)' if dados[:cached]}"
      end
      ActiveSupport::Notifications.subscribed(contar, 'sql.active_record', &)
      feitas.tally
    end

    def a_mais(muitas, poucas)
      muitas.to_h do |nome, feitas|
        [nome, feitas.to_h { |consulta, n| [consulta, n - poucas[nome].fetch(consulta, 0)] }.reject { |_, diferenca| diferenca.zero? }]
      end
    end

    def total(por_pedido)
      por_pedido.transform_values { |feitas| feitas.values.sum }
    end

    def pedidos
      {
        index: -> { get base },
        show: -> { get "#{base}/#{conversation.display_id}" },
        create: -> { post base }
      }
    end

    def mensagens_da_resposta(nome)
      corpo = response.parsed_body
      (nome == :index ? corpo.first : corpo)['messages']
    end

    # A mensagem como o _message.json.jbuilder a descreve, lida do banco uma a uma, sem preload: o que a rota devolvia antes.
    def esperada(mensagem)
      {
        'id' => mensagem.id, 'content' => mensagem.content, 'message_type' => mensagem.message_type_before_type_cast,
        'content_type' => mensagem.content_type, 'content_attributes' => mensagem.content_attributes,
        'created_at' => mensagem.created_at.to_i, 'conversation_id' => mensagem.conversation.display_id,
        'attachments' => mensagem.attachments.map(&:push_event_data), 'sender' => mensagem.sender.push_event_data
      }.as_json
    end

    before { api_channel.inbox.update!(lock_to_single_conversation: true) }

    it 'faz o mesmo número de consultas com 2 e com 10 mensagens, no index, no show e no create' do
      mensagens!(2)
      pedidos.each_value(&:call) # aquece o que só carrega no primeiro pedido
      poucas = pedidos.to_h do |nome, pedido|
        feitas = consultas { pedido.call }
        expect(response).to have_http_status(:success)
        expect(mensagens_da_resposta(nome).size).to eq(2)
        [nome, feitas]
      end

      mensagens!(8)
      muitas = pedidos.to_h do |nome, pedido|
        feitas = consultas { pedido.call }
        expect(mensagens_da_resposta(nome).size).to eq(10)
        [nome, feitas]
      end

      expect(total(muitas)).to eq(total(poucas)), -> { "consultas a mais com 10 mensagens: #{a_mais(muitas, poucas)}" }
    end

    it 'devolve as mesmas mensagens, na mesma ordem e com os mesmos campos, no index, no show e no create' do
      mensagens!(4)
      esperadas = Message.where(conversation: conversation).chat.map { |mensagem| esperada(Message.find(mensagem.id)) }

      pedidos.each do |nome, pedido|
        pedido.call
        expect(response).to have_http_status(:success)
        expect(mensagens_da_resposta(nome)).to eq(esperadas), "resposta do #{nome} mudou"
      end
    end
  end
end
