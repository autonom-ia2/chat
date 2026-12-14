require 'rails_helper'

# #3211 (Tarefa 21) — o catálogo dos agentes contratados e o "Contratar", pela API. O catálogo devolve só as chaves (os
# textos são da tela) e fica vazio sem a flag. A recusa é 422 com o código e o campo que a tela destaca (R14). #3270: o
# catálogo e o agente levam o preço e o estado do período grátis (`plano`), que a tela só formata.
RSpec.describe 'Autonomia agentes contratados: catálogo e contratar', type: :request do
  let(:account) { create(:account, internal_attributes: { 'autonomia_agents_enabled' => true }) }
  let(:admin) { create(:user, :administrator, account: account) }
  let(:agente_sem_funcao) { create(:user, account: account, role: :agent) }
  let(:catalogo_url) { "/api/v1/accounts/#{account.id}/autonomia/contratados" }
  let(:contratar_url) { "#{catalogo_url}/seguro_viagem_universal" }
  let(:tres_campos) { { nome_agente: 'Bia', nome_corretora: 'Corretora Exemplo', sobre_corretora: 'Corretora de seguros desde 2010.' } }
  let(:embedder) { instance_double(Autonomia::Agents::EmbeddingService, embed_batch: []) }
  let(:plano_novo) do
    { 'dias_gratis' => 7, 'preco_mensal_centavos' => 19_700, 'moeda' => 'BRL', 'situacao' => 'gratis', 'dias_restantes' => 7,
      'ultimo_dia_gratis' => nil, 'aceite' => nil, 'parada' => nil, 'liberado_por' => nil, 'saiu_do_zero' => false }
  end
  # #3719 PR 2: contratado, o plano diz também o último dia grátis (no fuso da conta, São Paulo por padrão).
  let(:plano_contratado) do
    plano_novo.merge('ultimo_dia_gratis' => (Time.current.in_time_zone('America/Sao_Paulo').to_date + 7).iso8601)
  end

  around { |example| with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true') { example.run } }

  before do
    enable_test_encryption!
    marcar_corretora!(account)
    account.enable_features!('agente_seguro_viagem_universal', 'agente_ferramentas_prontas', 'agente_ferramentas_prontas_consultas')
    # Contratar exige a chave de IA da própria conta; a de mentira não passa pelo provedor.
    allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
    create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account,
                               settings: { 'api_key' => 'chave-da-conta-teste' })
    allow(Autonomia::Agents::EmbeddingService).to receive(:new).and_return(embedder)
  end

  def com_funcao(permissoes)
    pessoa = create(:user, account: account, role: :agent)
    pessoa.account_users.find_by(account: account).update!(custom_role: create(:custom_role, account: account, permissions: permissoes))
    pessoa
  end

  describe 'GET contratados' do
    it 'lista só as chaves dos modelos disponíveis' do
      get catalogo_url, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq('modelos' => ['seguro_viagem_universal'], 'falta_chave_de_ia' => false,
                                         'planos' => { 'seguro_viagem_universal' => plano_novo })
    end

    it 'vazio sem a flag do modelo' do
      account.disable_features!('agente_seguro_viagem_universal')

      get catalogo_url, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq('modelos' => [], 'falta_chave_de_ia' => false, 'planos' => {})
    end

    it 'conta que não é corretora de seguros não recebe o modelo (#3269)' do
      Autonomia::Agents::Nicho.atribuir(account, nicho: Autonomia::Agents::Nicho::GERAL, perfil: nil)
      account.save!

      get catalogo_url, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq('modelos' => [], 'falta_chave_de_ia' => false, 'planos' => {})
    end

    describe 'o plano (#3270)' do
      def contratado_em(momento)
        agente = Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'sdr', instruction: 'retrato',
                                                  config: { 'contratado' => { 'modelo' => 'seguro_viagem_universal' } })
        agente.update_columns(created_at: momento) # rubocop:disable Rails/SkipsModelValidations
      end

      def plano_do_catalogo
        get catalogo_url, headers: admin.create_new_auth_token, as: :json
        response.parsed_body.dig('planos', 'seguro_viagem_universal')
      end

      it 'conta no meio do grátis: os dias que faltam' do
        contratado_em(2.days.ago)
        expect(plano_do_catalogo).to include('situacao' => 'gratis', 'dias_restantes' => 5)
      end

      it 'grátis vencido sem a liberação: pausado' do
        contratado_em(8.days.ago)
        expect(plano_do_catalogo).to include('situacao' => 'pausado', 'dias_restantes' => nil, 'preco_mensal_centavos' => 19_700)
      end

      it 'conta liberada: liberado, sem contagem' do
        contratado_em(8.days.ago)
        Autonomia::Agents::Contratados::Liberacao.atribuir(account, ['seguro_viagem_universal'])
        account.save!
        expect(plano_do_catalogo).to include('situacao' => 'liberado', 'dias_restantes' => nil)
      end
    end

    it 'agente sem função não lê o catálogo' do
      get catalogo_url, headers: agente_sem_funcao.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST contratados/:modelo' do
    it 'contrata e responde o agente com a marca pública' do
      post contratar_url, params: tres_campos, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:created)
      contratado = response.parsed_body['contratado']
      expect(contratado.except('perguntas')).to eq(
        'modelo' => 'seguro_viagem_universal', 'nome_agente' => 'Bia', 'nome_corretora' => 'Corretora Exemplo',
        'sobre_corretora' => 'Corretora de seguros desde 2010.', 'comportamento' => 'consultivo', 'acesso' => nil,
        'plano' => plano_contratado
      )
      # #3505: a lista do catálogo, só com o mínimo fixo ligado.
      expect(contratado['perguntas'].reject { |item| item['tirada'] }.pluck('id')).to eq(%w[destinos datas idades])
      expect(response.parsed_body).to include('name' => 'Bia', 'status' => 'draft')
      expect(Autonomia::Agents::Agent.find(response.parsed_body['id']).created_by).to eq(admin)
    end

    # #3719, guarda do invariante de `PlanoDeAgente#saiu_do_zero?`: a contratação grava o próprio início, inclusive
    # quando a liberação do super admin já tinha gravado o plano sem começo.
    it 'contratar grava o plano com o começo no início, que não conta como saída do 0' do
      account.update!(contratados_liberados: ['', 'seguro_viagem_universal'])
      post contratar_url, params: tres_campos, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:created)
      gratis = Autonomia::Agents::Contratados::Gratis
      plano = Autonomia::PlanoDeAgente.de(account, 'seguro_viagem_universal')
      expect(plano.gratis_desde).to be_present
      expect(plano.saiu_do_zero?(gratis.inicio(account, 'seguro_viagem_universal'), gratis.fuso_da_conta(account))).to be(false)
    end

    # #3505: o horário da equipe e o jeito de atender entram no contratar.
    it 'contrata com o horário da equipe e o jeito de atender' do
      horario = [{ day_of_week: 1, closed_all_day: false, open_all_day: false, open_hour: 9, open_minutes: 0, close_hour: 18,
                   close_minutes: 0 }]
      post contratar_url, params: tres_campos.merge(horario_equipe: horario, comportamento: 'objetivo'),
                          headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:created)
      contratado = response.parsed_body['contratado']
      expect(contratado['comportamento']).to eq('objetivo')
      expect(contratado['horario_equipe'].size).to eq(7)
      expect(contratado['horario_equipe'][1]).to include('open_hour' => 9, 'close_hour' => 18)
    end

    it 'horário que não é lista ou jeito fora dos dois: recusa com o campo' do
      [[{ horario_equipe: 'seg a sex' }, 'horario_equipe'], [{ horario_equipe: { day_of_week: 1 } }, 'horario_equipe'],
       [{ comportamento: 'formal' }, 'comportamento']].each do |extra, campo|
        post contratar_url, params: tres_campos.merge(extra), headers: admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body.slice('code', 'campo')).to eq('code' => campo, 'campo' => campo)
        expect(response.parsed_body['error']).not_to include('Translation missing')
      end
      expect(Autonomia::Agents::Agent.count).to eq(0)
    end

    it 'agente de quem só vê não contrata' do
      post contratar_url, params: tres_campos, headers: agente_sem_funcao.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(Autonomia::Agents::Agent.count).to eq(0)
    end

    it 'função só de ver os agentes não contrata' do
      post contratar_url, params: tres_campos, headers: com_funcao(%w[autonomia_view]).create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(Autonomia::Agents::Agent.count).to eq(0)
    end

    it 'função que gerencia os agentes contrata' do
      post contratar_url, params: tres_campos, headers: com_funcao(%w[autonomia_manage]).create_new_auth_token, as: :json

      expect(response).to have_http_status(:created)
    end

    it 'recusa com o campo que a tela destaca (R14)' do
      post contratar_url, params: tres_campos.merge(nome_corretora: '$nomeAgente'), headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body.slice('code', 'campo')).to eq('code' => 'marcador', 'campo' => 'nome_corretora')
      expect(response.parsed_body['error']).to eq(I18n.t('autonomia.contratados.recusa.marcador'))
      expect(Autonomia::Agents::Agent.count).to eq(0)
    end

    it 'nome do agente em branco: o campo é o motivo e o campo, com o texto do tamanho' do
      post contratar_url, params: tres_campos.merge(nome_agente: '  '), headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body.slice('code', 'campo')).to eq('code' => 'nome_agente', 'campo' => 'nome_agente')
      expect(response.parsed_body['error']).to include('120')
      expect(response.parsed_body['error']).not_to include('Translation missing')
    end

    it 'sem a flag: indisponivel, sem campo, nada criado' do
      account.disable_features!('agente_seguro_viagem_universal')

      post contratar_url, params: tres_campos, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('code' => 'indisponivel', 'campo' => nil,
                                              'error' => I18n.t('autonomia.contratados.recusa.indisponivel'))
      expect(Autonomia::Agents::Agent.count).to eq(0)
    end

    it 'conta que não é corretora de seguros: indisponivel, nada criado (#3269)' do
      marcar_corretora!(account, perfil: 'seguradora')

      post contratar_url, params: tres_campos, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('code' => 'indisponivel', 'campo' => nil)
      expect(Autonomia::Agents::Agent.count).to eq(0)
    end

    it 'conta sem a própria chave de IA: o catálogo mostra o modelo, e contratar diz o que falta' do
      Integrations::Hook.where(account_id: account.id, app_id: 'crm_kanban_ai').delete_all

      get catalogo_url, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body).to eq('modelos' => ['seguro_viagem_universal'], 'falta_chave_de_ia' => true,
                                         'planos' => { 'seguro_viagem_universal' => plano_novo })

      post contratar_url, params: tres_campos, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('code' => 'sem_chave_de_ia', 'campo' => nil,
                                              'error' => I18n.t('autonomia.contratados.recusa.sem_chave_de_ia'))
      expect(Autonomia::Agents::Agent.count).to eq(0)
    end

    it 'modelo fora do catálogo: indisponivel' do
      post "#{catalogo_url}/outro_modelo", params: tres_campos, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['code']).to eq('indisponivel')
    end

    it 'campo fora dos três não entra no agente' do
      post contratar_url, params: tres_campos.merge(agent_type: 'custom', instruction: 'forjada', config: { system_key: 'x' }),
                          headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:created)
      agente = Autonomia::Agents::Agent.find(response.parsed_body['id'])
      expect(agente.agent_type).to eq('sdr')
      expect(agente.instruction).not_to eq('forjada')
      expect(agente.config).not_to include('system_key')
    end
  end
end
