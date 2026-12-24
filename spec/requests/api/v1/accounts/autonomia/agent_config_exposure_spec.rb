require 'rails_helper'

# D5 — o jbuilder do agente expõe uma ALLOWLIST do jsonb `config`: chaves internas
# (knowledge_refresh_token, builder_active_thread_id, system_key, topic_map bruto...)
# nunca podem sair pela API.
RSpec.describe 'Autonomia agent config exposure', type: :request do
  let(:account) { create(:account, internal_attributes: { 'autonomia_agents_enabled' => true }) }
  let(:administrator) { create(:user, account: account, role: :administrator) }

  let!(:agent) do
    Autonomia::Agents::Agent.create!(
      account: account, name: 'Agente', agent_type: 'custom',
      config: {
        'handoff_strategy' => 'low_confidence',
        'handoff_target_id' => 42,
        'confidence_threshold' => 0.7,
        'with_knowledge' => true,
        'knowledge_confidence' => 0.9,
        'knowledge_summary' => 'resumo',
        'knowledge_refresh_token' => 'super-secret-refresh-token',
        'builder_active_thread_id' => 123,
        'topic_map' => [{ 'topic' => 'precos', 'confidence' => 0.4 }],
        'test_allowlist_phones' => ['+5511999999999']
      }
    )
  end

  around do |example|
    with_modified_env AUTONOMIA_AGENTS_ENABLED: 'true' do
      example.run
    end
  end

  describe 'GET /api/v1/accounts/:account_id/autonomia/agents/:id' do
    it 'exposes only the allowlisted config keys' do
      # Arrange / Act
      get "/api/v1/accounts/#{account.id}/autonomia/agents/#{agent.id}",
          headers: administrator.create_new_auth_token,
          as: :json

      # Assert
      expect(response).to have_http_status(:success)
      config = response.parsed_body['config']
      expect(config.keys).to match_array(
        %w[handoff_strategy handoff_target_id with_knowledge knowledge_confidence knowledge_summary]
      )
    end

    it 'never leaks internal config values anywhere in the payload' do
      # Arrange / Act
      get "/api/v1/accounts/#{account.id}/autonomia/agents/#{agent.id}",
          headers: administrator.create_new_auth_token,
          as: :json

      # Assert
      expect(response.body).not_to include('super-secret-refresh-token')
      expect(response.body).not_to include('builder_active_thread_id')
      expect(response.body).not_to include('test_allowlist_phones')
    end

    # #2490: a Confira de um rascunho reaberto lê o canal que o dono pediu ao Construtor.
    it 'exposes the channel the owner asked the Builder for' do
      agent.update!(config: agent.config.merge('canal_pedido' => 'instagram'))

      get "/api/v1/accounts/#{account.id}/autonomia/agents/#{agent.id}", headers: administrator.create_new_auth_token, as: :json

      expect(response.parsed_body['config']['canal_pedido']).to eq('instagram')
    end

    # #2858 F3: a Confira de um rascunho reaberto mostra "já vem com" a partir da escolha do Construtor; a sugestão
    # guardada e as dispensadas ficam só no servidor.
    it 'exposes the tools the Builder chose, not the stored suggestion' do
      agent.update!(config: agent.config.merge('ferramentas_sugeridas' => %w[fipe], 'ferramentas_tambem' => %w[cnpj],
                                               'prontas_sugestao' => { 'chaves' => %w[cep] }))

      get "/api/v1/accounts/#{account.id}/autonomia/agents/#{agent.id}", headers: administrator.create_new_auth_token, as: :json

      expect(response.parsed_body['config']).to include('ferramentas_sugeridas' => %w[fipe], 'ferramentas_tambem' => %w[cnpj])
      expect(response.parsed_body['config']).not_to have_key('prontas_sugestao')
    end
  end

  # #3530: o cartão da lista diz "· atende ligações"; a lista traz as ligações de cada agente, como a página dele.
  describe 'GET /api/v1/accounts/:account_id/autonomia/agents (ligações)' do
    def ligacoes_na_lista
      get "/api/v1/accounts/#{account.id}/autonomia/agents", headers: administrator.create_new_auth_token, as: :json
      expect(response).to have_http_status(:success)
      response.parsed_body['payload'].find { |item| item['id'] == agent.id }
    end

    it 'não traz as ligações sem as flags do agente de voz' do
      expect(ligacoes_na_lista).not_to have_key('ligacoes')
    end

    it 'com as flags, traz as ligações no mesmo formato da página do agente' do
      account.enable_features!('agente_de_voz', Waha::Ligacoes::Chave::FLAG)

      ligacoes = ligacoes_na_lista['ligacoes']

      expect(ligacoes.keys).to match_array(%w[regra canal chave_propria voz atende parada sotaques pronta falta porta_oficial porta_fora])
      expect(ligacoes).to include('regra' => nil, 'canal' => nil, 'chave_propria' => false, 'sotaques' => nil, 'pronta' => true,
                                  'falta' => nil, 'porta_oficial' => false)
    end

    # #3662: a lista dos sotaques só vem com o GPT-Live; sem ele, a gaveta não mostra a escolha do sotaque.
    it 'com o GPT-Live, traz os sotaques para escolher' do
      account.enable_features!('agente_de_voz', Waha::Ligacoes::Chave::FLAG, Autonomia::Agents::LigacoesNaTela::FLAG_DO_LIVE)

      expect(ligacoes_na_lista['ligacoes']['sotaques']).to eq(Autonomia::Agents::Voz::Sotaque::ESCOLHIVEIS)
    end

    it 'lê a chave e a parada da conta uma vez para a lista toda, não uma por agente' do
      account.enable_features!('agente_de_voz', Waha::Ligacoes::Chave::FLAG)
      criar_principal(account, nome: 'Outra')
      allow(Autonomia::Agents::LigacoesNaTela).to receive(:da_conta).and_call_original
      allow(Autonomia::Agents::Voz::Parada).to receive(:motivo).and_call_original

      ligacoes_na_lista

      expect(Autonomia::Agents::LigacoesNaTela).to have_received(:da_conta).once
      expect(Autonomia::Agents::Voz::Parada).to have_received(:motivo).once
    end
  end

  describe 'PATCH /api/v1/accounts/:account_id/autonomia/agents/:id' do
    # #2490: só o Construtor escreve o canal pedido; a API de edição não o troca.
    it 'keeps the channel asked to the Builder when the config is saved through the API' do
      agent.update!(config: agent.config.merge('canal_pedido' => 'instagram'))

      patch "/api/v1/accounts/#{account.id}/autonomia/agents/#{agent.id}",
            params: { agent: { config: { canal_pedido: 'whatsapp', handoff_target_id: 7 } } },
            headers: administrator.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
      expect(agent.reload.config).to include('canal_pedido' => 'instagram', 'handoff_target_id' => 7)
    end
  end

  # #4066: a opção "Responder sobre o seguro do cliente", na página e na lista.
  describe 'o seguro do cliente' do
    let(:cabecalho) { administrator.create_new_auth_token }

    def ligar(valor)
      patch "/api/v1/accounts/#{account.id}/autonomia/agents/#{agent.id}", params: { agent: { config: { responde_sobre_o_seguro: valor } } },
                                                                           headers: cabecalho, as: :json
      expect(response).to have_http_status(:success)
      response.parsed_body['seguro_do_cliente']
    end

    it 'liga e desliga sem mexer no resto da configuração, e a lista diz o mesmo', :aggregate_failures do
      com_a_carteira!(account).enable_features!('agente_conhece_seguro')

      expect(ligar('true')).to include('ligado' => true, 'tem_seguros' => false, 'oficiais' => [])
      expect(agent.reload.config).to include('responde_sobre_o_seguro' => true, 'handoff_target_id' => 42)

      get "/api/v1/accounts/#{account.id}/autonomia/agents", headers: cabecalho, as: :json
      expect(response.parsed_body['payload'].sole['seguro_do_cliente']).to include('ligado' => true)

      expect(ligar(false)).to include('ligado' => false)
    end

    it 'não vem na conta sem a flag' do
      expect(ligar(true)).to be_nil
    end
  end
end
