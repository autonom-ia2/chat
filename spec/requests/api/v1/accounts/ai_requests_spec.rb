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
    # #4189: a tela sabe na hora que a resposta não vem, em vez de esperar os 30 minutos do pedido.
    get request['poll_url'], headers: headers
    expect(response.parsed_body).to eq('status' => 'failed', 'result' => nil)
  end

  it 'keeps the finished answer when the job comes back to the queue' do
    post url, params: { task: 'summarize' }, headers: headers, as: :json
    id = response.parsed_body['id']
    Crm::Ai::InteractiveJob.perform_now(id)
    # Quem respondia terminou entre a leitura e a marca de quem voltou.
    allow(Crm::Ai::InteractiveRequest).to receive(:read).and_call_original
    allow(Crm::Ai::InteractiveRequest).to receive(:read).with(id).and_return('status' => 'pending', 'operation' => 'copilot_run')
    Crm::Ai::InteractiveJob.perform_now(id)

    allow(Crm::Ai::InteractiveRequest).to receive(:read).and_call_original
    expect(Crm::Ai::InteractiveRequest.read(id)).to include('status' => 'done', 'result' => result.to_h.stringify_keys)
    expect(service).to have_received(:perform).once

    # O Redis falha para quem voltou: a resposta pronta continua lá.
    allow(Crm::Ai::InteractiveRequest).to receive(:claim).and_raise(Redis::TimeoutError)
    allow(Crm::Ai::InteractiveRequest).to receive(:read).with(id).and_return('status' => 'pending', 'operation' => 'copilot_run')
    Crm::Ai::InteractiveJob.perform_now(id)
    allow(Crm::Ai::InteractiveRequest).to receive(:read).and_call_original
    expect(Crm::Ai::InteractiveRequest.read(id)).to include('status' => 'done')
  end

  # #4189 — a internet caiu antes de a tela saber que a pergunta chegou: ela vai outra vez com o id que a tela sorteou.
  describe 'a mesma pergunta ao copiloto mandada duas vezes' do
    let(:pedido_id) { SecureRandom.uuid }
    let(:service) { instance_double(Autonomia::Copilot::ConversationChat, perform: result) }
    let(:prefixo) { Crm::Ai::InteractiveRequest::PREFIX }

    before { allow(Autonomia::Copilot::ConversationChat).to receive(:new).and_return(service) }

    def enviar(id: pedido_id, conversa: conversation, como: headers)
      post "/api/v1/accounts/#{account.id}/autonomia/conversations/#{conversa.display_id}/copilot/chat",
           params: { agent_id: 1, message: 'Resuma', pedido_id: id }, headers: como, as: :json
    end

    # Sem corpo na resposta, quebra: um envio recusado não pode passar por "outro pedido".
    def perguntar(**)
      enviar(**)
      response.parsed_body['id']
    end

    def buscar(id, como: headers)
      get "/api/v1/accounts/#{account.id}/ai_requests/#{id}", headers: como
      response.parsed_body if response.body.present?
    end

    # O job começou há tantos segundos e não respondeu.
    def parar_no_meio(id, segundos)
      Crm::Ai::InteractiveRequest.claim(id)
      Redis::Alfred.expire("#{prefixo}#{id}:claimed", Crm::Ai::InteractiveRequest::TTL.to_i - segundos)
    end

    it 'devolve a resposta que já saiu, sem gerar outra' do
      primeiro = perguntar
      Crm::Ai::InteractiveJob.perform_now(primeiro)

      expect { expect(perguntar).to eq(primeiro) }.not_to have_enqueued_job(Crm::Ai::InteractiveJob)
      expect(buscar(primeiro)).to include('status' => 'done', 'result' => result.to_h.stringify_keys)
      expect(service).to have_received(:perform).once
    end

    it 'o id da tela não é a chave do pedido: não grava por cima de um que existe' do
      de_outra_pessoa = Crm::Ai::InteractiveRequest.create(
        account_user: create(:user, account: account).account_users.first, operation: 'copilot_text', inputs: {}, locale: 'en'
      )
      antes = Crm::Ai::InteractiveRequest.read(de_outra_pessoa)

      expect(perguntar(id: de_outra_pessoa)).not_to eq(de_outra_pessoa)
      expect(Crm::Ai::InteractiveRequest.read(de_outra_pessoa)).to eq(antes)
    end

    it 'outra pessoa, ou outra conversa, com o mesmo id não recebe a resposta' do
      primeiro = perguntar
      Crm::Ai::InteractiveJob.perform_now(primeiro)
      outra_pessoa = create(:user, account: account, role: :administrator).create_new_auth_token

      dela = perguntar(como: outra_pessoa)
      expect(dela).to be_present
      expect(dela).not_to eq(primeiro)
      expect(buscar(dela, como: outra_pessoa)).to eq('status' => 'pending', 'result' => nil)
      buscar(primeiro, como: outra_pessoa)
      expect(response).to have_http_status(:not_found)

      noutra_conversa = perguntar(conversa: create(:conversation, account: account))
      expect(noutra_conversa).to be_present
      expect(noutra_conversa).not_to eq(primeiro)
    end

    it 'dois envios no mesmo instante: só um vai para a fila, e os dois recebem o mesmo pedido' do
      primeiro = perguntar
      # O segundo olhou antes de o primeiro guardar o dele.
      vezes = 0
      allow_any_instance_of(Crm::Ai::PedidoDaTela).to receive(:atual).and_wrap_original do |original| # rubocop:disable RSpec/AnyInstance
        vezes += 1
        vezes == 1 ? nil : original.call
      end

      expect { expect(perguntar).to eq(primeiro) }.not_to have_enqueued_job(Crm::Ai::InteractiveJob)
    end

    it 'a fila recusou: a tela sabe, e o toque seguinte gera a resposta' do
      allow(Crm::Ai::InteractiveJob).to receive(:perform_later).and_raise(ActiveJob::EnqueueError)
      enviar
      expect(response).to have_http_status(:service_unavailable)
      allow(Crm::Ai::InteractiveJob).to receive(:perform_later).and_call_original

      expect { perguntar }.to have_enqueued_job(Crm::Ai::InteractiveJob)
      expect(response).to have_http_status(:accepted)
    end

    it 'o pedido que parou no meio não prende a mensagem: passado o tempo da resposta, sai outro' do
      maximo = Autonomia::Agents::Copilot.tempo_maximo(nil)
      primeiro = perguntar
      parar_no_meio(primeiro, maximo - 5)
      expect(perguntar).to eq(primeiro)

      Redis::Alfred.expire("#{prefixo}#{primeiro}:claimed", Crm::Ai::InteractiveRequest::TTL.to_i - maximo - 5)
      segundo = perguntar
      expect(segundo).to be_present
      expect(segundo).not_to eq(primeiro)

      # O job do que parou reapareceu: não gera uma resposta que ninguém espera.
      Crm::Ai::InteractiveJob.perform_now(primeiro)
      expect(service).not_to have_received(:perform)
    end

    it 'o servidor parou no meio da resposta: o job que volta avisa a tela, e o toque gera outra' do
      primeiro = perguntar
      Crm::Ai::InteractiveRequest.claim(primeiro)
      Crm::Ai::InteractiveJob.perform_now(primeiro)
      expect(buscar(primeiro)).to include('status' => 'failed')
      expect(service).not_to have_received(:perform)

      segundo = perguntar
      expect(segundo).not_to eq(primeiro)
      Crm::Ai::InteractiveJob.perform_now(segundo)
      expect(buscar(segundo)).to include('status' => 'done')
    end

    it 'o que falhou, e a IA que estava fora do ar, dão lugar a outro pedido' do
      primeiro = perguntar
      Crm::Ai::InteractiveRequest.finish(primeiro, status: 'failed')
      segundo = perguntar
      expect(segundo).not_to eq(primeiro)

      Crm::Ai::InteractiveRequest.finish(segundo, status: 'done', result: { available: false })
      expect(perguntar).not_to eq(segundo)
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

    it 'sem id, ou com um que não é id, cada envio é um pedido' do
      [nil, 'qualquer coisa'].each do |id|
        primeiro = perguntar(id: id)
        expect(primeiro).to be_present
        expect(perguntar(id: id)).not_to eq(primeiro)
      end
    end

    it 'as outras telas continuam iguais: o id não é lido, e a fila que recusa segue dando erro' do
      allow(Crm::Ai::PedidoDaTela).to receive(:new).and_call_original
      primeiro, segundo = Array.new(2) do
        post url, params: { task: 'summarize', pedido_id: pedido_id }, headers: headers, as: :json
        response.parsed_body['id']
      end
      expect(primeiro).to be_present
      expect(segundo).not_to eq(primeiro)
      expect(Crm::Ai::PedidoDaTela).not_to have_received(:new)

      allow(Crm::Ai::InteractiveJob).to receive(:perform_later).and_raise(ActiveJob::EnqueueError)
      post url, params: { task: 'summarize' }, headers: headers, as: :json
      expect(response).to have_http_status(:internal_server_error)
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
