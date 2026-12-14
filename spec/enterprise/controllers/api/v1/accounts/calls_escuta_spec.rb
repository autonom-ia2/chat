require 'rails_helper'

# #3890: ouvir uma ligação em andamento pela página Ligações.
RSpec.describe 'Calls API: ouvir ao vivo', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator, name: 'Rodrigo Victor', display_name: 'Rodrigo Victor') }
  let(:agente) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:motor) { instance_double(Waha::Ligacoes::Motor, endereco_do_audio: 'wss://motor/audio?token=t') }
  let!(:call) do
    create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C1',
                  status: 'in_progress', accepted_by_agent: admin, started_at: 1.minute.ago)
  end

  before do
    create(:inbox_member, user: agente, inbox: inbox)
    allow(Waha::EngineCapabilities).to receive(:listen_calls?).and_return(true)
    allow(Waha::Ligacoes::Motor).to receive(:da_ligacao).and_return(motor)
  end

  def dar_a_chave(user)
    AccountUser.find_by(account: account, user: user)
               .update!(custom_role: create(:custom_role, account: account, permissions: ['call_listen']))
  end

  describe 'GET /calls/agora' do
    it 'sem a chave: a faixa não aparece' do
      get "/api/v1/accounts/#{account.id}/calls/agora", headers: agente.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('pode_ouvir' => false, 'ligacoes' => [])
    end

    it 'com a chave: as ligações em andamento das caixas da pessoa, com quem atende e se dá para ouvir' do
      dar_a_chave(agente)
      outra = create(:inbox, account: account)
      create(:call, account: account, inbox: outra, conversation: create(:conversation, account: account, inbox: outra),
                    provider: :waha, status: 'in_progress')

      get "/api/v1/accounts/#{account.id}/calls/agora", headers: agente.create_new_auth_token

      body = response.parsed_body
      expect(body).to include('pode_ouvir' => true, 'maximo' => 3)
      expect(body['ligacoes'].pluck('id')).to eq([call.id])
      expect(body['ligacoes'].first).to include('ouvir' => 'pode', 'inbox_name' => inbox.name,
                                                'atende' => { 'tipo' => 'pessoa', 'user_id' => admin.id, 'nome' => 'Rodrigo Victor' })
    end
  end

  describe 'POST /calls/:id/escuta' do
    it 'sem a chave: 403 com quem pode liberar' do
      post "/api/v1/accounts/#{account.id}/calls/#{call.id}/escuta", headers: agente.create_new_auth_token

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body).to eq('erro' => 'sem_permissao', 'administradores' => ['Rodrigo Victor'])
    end

    it 'com a chave: 201 com o som e o formato, e o histórico guarda quem ouviu' do
      dar_a_chave(agente)

      post "/api/v1/accounts/#{account.id}/calls/#{call.id}/escuta", headers: agente.create_new_auth_token

      expect(response).to have_http_status(:created)
      expect(response.parsed_body).to include('audio_url' => 'wss://motor/audio?token=t', 'ouvinte' => "u#{agente.id}")
      expect(response.parsed_body['formato']).to include('taxa' => 16_000, 'canais' => 2)
      expect(Enterprise::AuditLog.where(auditable: call, action: 'listen', user: agente).count).to eq(1)
    end

    it 'caixa que a pessoa não vê: 404, como a ligação que não existe' do
      dar_a_chave(agente)
      outra = create(:inbox, account: account)
      de_fora = create(:call, account: account, inbox: outra, conversation: create(:conversation, account: account, inbox: outra),
                              provider: :waha, status: 'in_progress')

      post "/api/v1/accounts/#{account.id}/calls/#{de_fora.id}/escuta", headers: agente.create_new_auth_token

      expect(response).to have_http_status(:not_found)
    end

    it 'a recusa chega com o código que a tela traduz' do
      call.update!(status: 'completed')

      post "/api/v1/accounts/#{account.id}/calls/#{call.id}/escuta", headers: admin.create_new_auth_token

      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body).to eq('erro' => 'ligacao_acabou')
    end
  end
end
