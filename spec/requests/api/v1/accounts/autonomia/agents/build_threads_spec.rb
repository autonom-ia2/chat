require 'rails_helper'

# Robustez do Construtor (E1–E4): histórico do assistant visível no reload, retry que
# reexecuta a geração, trava de build concorrente e dedupe por client_message_id.
RSpec.describe 'Autonomia agent build threads', type: :request do
  let(:account) { create(:account, internal_attributes: { 'autonomia_agents_enabled' => true }) }
  let(:administrator) { create(:user, account: account, role: :administrator) }
  let(:thread) { Autonomia::Agents::BuildThread.create!(account: account, created_by: administrator) }

  around do |example|
    with_modified_env AUTONOMIA_AGENTS_ENABLED: 'true' do
      example.run
    end
  end

  before do
    allow(Autonomia::Agents::Builder::SubmitJob).to receive(:perform_later)
  end

  def post_message(params)
    post "/api/v1/accounts/#{account.id}/autonomia/build_threads/#{thread.id}/messages",
         params: params,
         headers: administrator.create_new_auth_token,
         as: :json
  end

  def post_retry
    post "/api/v1/accounts/#{account.id}/autonomia/build_threads/#{thread.id}/retry",
         headers: administrator.create_new_auth_token,
         as: :json
  end

  describe 'GET /autonomia/build_threads/:id (E1)' do
    it 'returns persisted assistant turns so a reload keeps the interview thread' do
      # Arrange
      thread.append_message!('user', 'Quero um agente de suporte')
      thread.append_message!('assistant', 'Qual o nome do agente?')

      # Act
      get "/api/v1/accounts/#{account.id}/autonomia/build_threads/#{thread.id}",
          headers: administrator.create_new_auth_token,
          as: :json

      # Assert
      expect(response).to have_http_status(:success)
      messages = response.parsed_body['payload']['messages']
      expect(messages.pluck('role')).to eq(%w[user assistant])
      expect(messages.last['content']).to eq('Qual o nome do agente?')
    end

    # #2490: a Confira lê o canal que o dono pediu; thread antiga, sem a leitura, não manda o campo.
    it 'returns the channel the owner asked for only when the Builder read one' do
      get_thread = lambda do
        get "/api/v1/accounts/#{account.id}/autonomia/build_threads/#{thread.id}",
            headers: administrator.create_new_auth_token, as: :json
        response.parsed_body['payload']['state']
      end

      expect(get_thread.call).not_to have_key('canal_pedido')

      thread.update!(state: thread.state.to_h.merge('canal_pedido' => 'instagram'))
      expect(get_thread.call['canal_pedido']).to eq('instagram')
    end

    # #3547: na criação, as respostas prontas da pergunta valem para toda conta; no ajuste, só com o piloto ligado.
    it 'returns the ready answers while creating, even without the pilot, and not when adjusting a closed agent' do
      get_thread = lambda do
        get "/api/v1/accounts/#{account.id}/autonomia/build_threads/#{thread.id}",
            headers: administrator.create_new_auth_token, as: :json
        response.parsed_body['payload']['state']
      end
      thread.update!(state: thread.state.to_h.merge('opcoes_de_resposta' => ['Auto e residencial', 'Vida e saúde']))

      expect(get_thread.call['opcoes_de_resposta']).to eq(['Auto e residencial', 'Vida e saúde'])

      fechado = Autonomia::Agents::Agent.create!(account: account, name: 'Clara', agent_type: 'support', mode: :guided,
                                                 instruction: 'Instrução fechada.')
      thread.update!(agent: fechado)
      expect(get_thread.call).not_to have_key('opcoes_de_resposta')
    end
  end

  describe 'POST /autonomia/build_threads/:id/messages (E3)' do
    it 'rejects a new turn with 409 build_in_progress while a fresh build is processing' do
      # Arrange
      thread.begin_build!

      # Act
      post_message(message: 'mais uma resposta')

      # Assert
      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body['code']).to eq('build_in_progress')
      expect(Array(thread.reload.messages)).to be_empty
      expect(Autonomia::Agents::Builder::SubmitJob).not_to have_received(:perform_later)
    end

    it 'accepts a new turn when the processing build is stale' do
      # Arrange
      old_token = thread.begin_build!

      # Act
      travel_to(10.minutes.from_now) do
        post_message(message: 'destrava, o job morreu')
      end

      # Assert
      expect(response).to have_http_status(:accepted)
      expect(thread.reload.build_token).not_to eq(old_token)
      expect(Autonomia::Agents::Builder::SubmitJob).to have_received(:perform_later).once
    end
  end

  describe 'POST /autonomia/build_threads/:id/messages (E4/T6 idempotency)' do
    it 'answers a replayed turn with the same client_message_id idempotently, without a duplicate turn or job' do
      # Arrange
      cid = SecureRandom.uuid

      # Act — the replay hits while the first build is still processing (double-click / network retry)
      post_message(message: 'Quero um agente de suporte', client_message_id: cid)
      post_message(message: 'Quero um agente de suporte', client_message_id: cid)

      # Assert — 200 with the current state, single persisted turn, single enqueued job
      expect(response).to have_http_status(:ok)
      user_turns = Array(thread.reload.messages).select { |m| m['role'] == 'user' }
      expect(user_turns.size).to eq(1)
      expect(user_turns.first['cid']).to eq(cid)
      expect(Autonomia::Agents::Builder::SubmitJob).to have_received(:perform_later).once
    end

    it 'treats the same client_message_id as a replay even after the build settled' do
      # Arrange
      cid = SecureRandom.uuid
      post_message(message: 'Quero um agente de suporte', client_message_id: cid)
      thread.reload.update!(status: :open)

      # Act
      post_message(message: 'Quero um agente de suporte', client_message_id: cid)

      # Assert
      expect(response).to have_http_status(:ok)
      expect(Array(thread.reload.messages).count { |m| m['role'] == 'user' }).to eq(1)
      expect(Autonomia::Agents::Builder::SubmitJob).to have_received(:perform_later).once
    end
  end

  # #2489 (1) — antes do rascunho, o turno leva os nomes dos arquivos que ainda vão subir.
  describe 'POST /autonomia/build_threads/:id/messages (materials on the way)' do
    it 'keeps the file names on the user turn, one line each' do
      post_message(message: 'Segue a tabela', materiais_a_caminho: ["tabela\n.pdf", ''])

      expect(response).to have_http_status(:accepted)
      turn = Array(thread.reload.messages).reverse.find { |m| m['role'] == 'user' }
      expect(turn['materiais_a_caminho']).to eq(['tabela .pdf'])
    end

    # Strong params descarta a lista inteira quando ela traz algo que não é texto (o front só manda nomes).
    it 'drops a list that carries a hash or a nested list, so neither becomes a name' do
      post_message(message: 'Segue', materiais_a_caminho: ['tabela.pdf', { 'nome' => 'x' }, ['y']])

      expect(response).to have_http_status(:accepted)
      turn = Array(thread.reload.messages).reverse.find { |m| m['role'] == 'user' }
      expect(turn).not_to have_key('materiais_a_caminho')
    end

    it 'ignores a hash in place of the list' do
      post_message(message: 'Segue', materiais_a_caminho: { 'nome' => 'tabela.pdf' })

      expect(response).to have_http_status(:accepted)
      turn = Array(thread.reload.messages).reverse.find { |m| m['role'] == 'user' }
      expect(turn).not_to have_key('materiais_a_caminho')
    end

    it 'keeps the names on the first turn, when the thread opens with the message' do
      post "/api/v1/accounts/#{account.id}/autonomia/build_threads",
           params: { type: 'support', message: 'Vendo seguro viagem', materiais_a_caminho: ['tabela.pdf'] },
           headers: administrator.create_new_auth_token,
           as: :json

      expect(response).to have_http_status(:accepted)
      aberta = Autonomia::Agents::BuildThread.where(account: account).order(:id).last
      turn = Array(aberta.messages).find { |m| m['role'] == 'user' }
      expect(turn['content']).to eq('Vendo seguro viagem')
      expect(turn['materiais_a_caminho']).to eq(['tabela.pdf'])
    end

    it 'leaves the turn as before when nothing is on the way' do
      post_message(message: 'Atendo de seg a sex')

      turn = Array(thread.reload.messages).reverse.find { |m| m['role'] == 'user' }
      expect(turn).not_to have_key('materiais_a_caminho')
    end
  end

  describe 'POST /autonomia/build_threads/:id/retry (E2)' do
    it 're-enqueues the build for a failed thread with a fresh token' do
      # Arrange
      token = thread.begin_build!
      thread.mark_failed!(token, 'build_error')

      # Act
      post_retry

      # Assert
      expect(response).to have_http_status(:accepted)
      expect(thread.reload).to be_processing
      expect(thread.build_token).not_to eq(token)
      expect(Autonomia::Agents::Builder::SubmitJob).to have_received(:perform_later).with(thread.id, thread.build_token)
    end

    it 'rejects retry with 409 while a fresh build is still processing' do
      # Arrange
      thread.begin_build!

      # Act
      post_retry

      # Assert
      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body['code']).to eq('build_in_progress')
      expect(Autonomia::Agents::Builder::SubmitJob).not_to have_received(:perform_later)
    end

    it 'rejects retry for a thread that has not failed' do
      # Act
      post_retry

      # Assert
      expect(response).to have_http_status(:unprocessable_entity)
      expect(Autonomia::Agents::Builder::SubmitJob).not_to have_received(:perform_later)
    end
  end
end
