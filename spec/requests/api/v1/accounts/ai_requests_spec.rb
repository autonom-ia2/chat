require 'rails_helper'

RSpec.describe 'Interactive AI requests', type: :request do
  let(:account) { create(:account, internal_attributes: { 'autonomia_agents_enabled' => true }) }
  let(:user) { create(:user, account: account, role: :administrator) }
  let(:headers) { user.create_new_auth_token }
  let(:conversation) { create(:conversation, account: account) }
  let(:url) { "/api/v1/accounts/#{account.id}/autonomia/conversations/#{conversation.display_id}/copilot" }
  let(:result) { Autonomia::Copilot::ConversationCopilot::Result.new(text: 'resposta', grounded: true, available: true) }
  let(:service) { instance_double(Autonomia::Copilot::ConversationCopilot, perform: result) }

  around do |example|
    with_modified_env AUTONOMIA_AGENTS_ENABLED: 'true', CRM_KANBAN_ENABLED: 'true', CRM_COPILOT_ENABLED: 'true' do
      example.run
    end
  end

  before { allow(Autonomia::Copilot::ConversationCopilot).to receive(:new).and_return(service) }

  it 'returns immediately, performs in a job and preserves the response fields' do
    post url, params: { task: 'summarize' }, headers: headers, as: :json
    expect(response).to have_http_status(:accepted)
    request = response.parsed_body
    expect(service).not_to have_received(:perform)
    get request['poll_url'], headers: headers
    expect(response.parsed_body['status']).to eq('pending')

    Crm::Ai::InteractiveJob.perform_now(request['id'])
    get request['poll_url'], headers: headers
    expect(response.parsed_body).to include('status' => 'done', 'result' => result.to_h.stringify_keys)
  end

  it 'does not expose the result to another member of the same account' do
    post url, params: { task: 'summarize' }, headers: headers, as: :json
    poll_url = response.parsed_body['poll_url']
    other = create(:user, account: account, role: :administrator)
    get poll_url, headers: other.create_new_auth_token
    expect(response).to have_http_status(:not_found)
  end

  it 'does not expose the result in another account' do
    post url, params: { task: 'summarize' }, headers: headers, as: :json
    id = response.parsed_body['id']
    other_account = create(:account)
    create(:account_user, account: other_account, user: user, role: :administrator)
    get "/api/v1/accounts/#{other_account.id}/ai_requests/#{id}", headers: headers
    expect(response).to have_http_status(:not_found)
  end

  it 'does not call the model after access to the conversation is revoked' do
    agent = create(:user, account: account, role: :agent)
    create(:inbox_member, inbox: conversation.inbox, user: agent)
    agent_headers = agent.create_new_auth_token
    post url, params: { task: 'summarize' }, headers: agent_headers, as: :json
    request = response.parsed_body
    Crm::InboxSetting.create!(account: account, inbox: conversation.inbox, visibility_mode: :assigned_only)

    Crm::Ai::InteractiveJob.perform_now(request['id'])
    expect(service).not_to have_received(:perform)
    expect(Crm::Ai::InteractiveRequest.read(request['id'])['status']).to eq('failed')
    get request['poll_url'], headers: agent_headers
    expect(response).to have_http_status(:unauthorized)
  end

  it 'marks failure without retrying the whole operation or exposing the exception' do
    allow(service).to receive(:perform).and_raise(StandardError, 'private diagnostic')
    post url, params: { task: 'summarize' }, headers: headers, as: :json
    request = response.parsed_body
    Crm::Ai::InteractiveJob.perform_now(request['id'])
    Crm::Ai::InteractiveJob.perform_now(request['id'])
    get request['poll_url'], headers: headers
    expect(response.parsed_body['status']).to eq('failed')
    expect(response.body).not_to include('private diagnostic')
    expect(service).to have_received(:perform).once
  end

  it 'does not execute queued work for an account suspended after submission' do
    post url, params: { task: 'summarize' }, headers: headers, as: :json
    request = response.parsed_body
    account.update!(status: :suspended)
    Crm::Ai::InteractiveJob.perform_now(request['id'])
    expect(service).not_to have_received(:perform)
    expect(Crm::Ai::InteractiveRequest.read(request['id'])['status']).to eq('failed')
  end

  it 'does not replay an already claimed operation after a worker restart' do
    post url, params: { task: 'summarize' }, headers: headers, as: :json
    request = response.parsed_body
    expect(Crm::Ai::InteractiveRequest.claim(request['id'])).to be_truthy
    Crm::Ai::InteractiveJob.perform_now(request['id'])
    expect(service).not_to have_received(:perform)
  end

  # #4189 — a internet caiu antes de a tela saber que a pergunta chegou: ela vai outra vez com o id que a tela sorteou.
  describe 'a mesma pergunta ao copiloto mandada duas vezes' do
    let(:pedido_id) { SecureRandom.uuid }
    let(:service) { instance_double(Autonomia::Copilot::ConversationChat, perform: result) }

    before { allow(Autonomia::Copilot::ConversationChat).to receive(:new).and_return(service) }

    def perguntar(id: pedido_id, conversa: conversation, como: headers)
      post "/api/v1/accounts/#{account.id}/autonomia/conversations/#{conversa.display_id}/copilot/chat",
           params: { agent_id: 1, message: 'Resuma', pedido_id: id }, headers: como, as: :json
      response.parsed_body['id']
    end

    it 'devolve a resposta que já saiu, sem gerar outra' do
      expect(perguntar).to eq(pedido_id)
      Crm::Ai::InteractiveJob.perform_now(pedido_id)

      expect(perguntar).to eq(pedido_id)
      Crm::Ai::InteractiveJob.perform_now(pedido_id)
      get "/api/v1/accounts/#{account.id}/ai_requests/#{pedido_id}", headers: headers

      expect(response.parsed_body).to include('status' => 'done', 'result' => result.to_h.stringify_keys)
      expect(service).to have_received(:perform).once
    end

    it 'chegou outra vez antes de responder: os dois jobs dão uma resposta só' do
      perguntar
      expect { perguntar }.to have_enqueued_job(Crm::Ai::InteractiveJob).with(pedido_id)
      2.times { Crm::Ai::InteractiveJob.perform_now(pedido_id) }

      expect(service).to have_received(:perform).once
    end

    it 'a trava do job vence junto com o pedido, e não segura o próximo com o mesmo id' do
      perguntar
      chave = "#{Crm::Ai::InteractiveRequest::PREFIX}#{pedido_id}"
      Redis::Alfred.expire(chave, 60)
      Crm::Ai::InteractiveJob.perform_now(pedido_id)

      expect(Redis::Alfred.ttl("#{chave}:claimed")).to be_between(1, 60)
    end

    it 'não conta a repetição no limite por minuto' do
      with_modified_env AUTONOMIA_COPILOT_LIMIT_PER_MINUTE: '1' do
        perguntar
        perguntar
        expect(response).to have_http_status(:accepted)
        perguntar(id: SecureRandom.uuid)
        expect(response).to have_http_status(:too_many_requests)
      end
    end

    it 'o id em uso por outra pessoa, ou noutra conversa, vira outro pedido' do
      perguntar
      outra_pessoa = create(:user, account: account, role: :administrator)
      expect([nil, pedido_id]).not_to include(perguntar(como: outra_pessoa.create_new_auth_token))
      expect([nil, pedido_id]).not_to include(perguntar(conversa: create(:conversation, account: account)))
    end

    it 'sem id, ou com um que não é id, o servidor sorteia' do
      [nil, 'qualquer coisa'].each do |id|
        expect(perguntar(id: id)).to be_present
        expect(response.parsed_body['id']).not_to eq(id)
      end
    end
  end

  it 'does not recreate an expired request' do
    post url, params: { task: 'summarize' }, headers: headers, as: :json
    request = response.parsed_body
    Redis::Alfred.delete("#{Crm::Ai::InteractiveRequest::PREFIX}#{request['id']}")
    Crm::Ai::InteractiveRequest.finish(request['id'], status: 'done', result: { text: 'late' })
    Crm::Ai::InteractiveJob.perform_now(request['id'])
    get request['poll_url'], headers: headers
    expect(response).to have_http_status(:not_found)
    expect(service).not_to have_received(:perform)
  end
end
