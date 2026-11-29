require 'rails_helper'

# #3273 (T8) — o acesso da corretora na Justos pela API: `broker_id` e CNPJ conferidos por um login real (WebMock no
# token do parceiro e no login) e a comissão da corretora (10 a 25, padrão 10). A comissão é financeiro: só o
# administrador a grava e só ele a vê; o PATCH dela não chama a Justos e não existe PUT no acesso.
RSpec.describe 'Autonomia agente contratado: acesso da corretora na Justos e comissão', type: :request do
  let(:account) { create(:account, internal_attributes: { 'autonomia_agents_enabled' => true }) }
  let(:outra_conta) { create(:account, internal_attributes: { 'autonomia_agents_enabled' => true }) }
  let(:admin) { create(:user, :administrator, account: account) }
  let(:agente_sem_funcao) { create(:user, account: account, role: :agent) }
  let(:token_url) { 'https://parceiro.exemplo.test/token' }
  let(:login_url) { 'https://api.justos.com.br/brokers/auth/api-token' }
  let(:marca) do
    { 'modelo' => 'seguro_auto_justos', 'nome_agente' => 'Agente Auto', 'nome_corretora' => 'Corretora Exemplo',
      'sobre_corretora' => 'Corretora de seguros desde 2010.' }
  end
  let(:agente) { contratado_em(account) }
  let(:agent_url) { "/api/v1/accounts/#{account.id}/autonomia/agents/#{agente.id}" }
  let(:acesso_url) { "#{agent_url}/acesso_da_seguradora" }
  let(:credenciais) { { broker_id: 'corretora-teste', cnpj: '12.345.678/0001-90' } }
  let!(:login) do
    stub_request(:post, login_url)
      .with(body: { 'token' => 'jwt-teste', 'brokerId' => 'corretora-teste', 'cpf_cnpj' => '12345678000190' })
      .to_return(status: 200, body: { 'token' => 'bearer-teste' }.to_json)
  end

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', JUSTOS_TOKEN_URL: token_url, JUSTOS_ISS: nil, JUSTOS_API_URL: nil) do
      example.run
    end
  end

  before do
    enable_test_encryption!
    [account, outra_conta].each do |conta|
      marcar_corretora!(conta)
      conta.enable_features!('agente_seguro_auto_justos')
    end
    stub_request(:get, token_url).with(query: { 'iss' => 'hub2you' })
                                 .to_return(status: 200, body: { 'token' => 'jwt-teste' }.to_json)
  end

  def contratado_em(conta, marca_do_agente = marca)
    Autonomia::Agents::Agent.create!(account: conta, name: marca_do_agente['nome_agente'], agent_type: 'sdr',
                                     instruction: 'retrato do nascimento', config: { 'contratado' => marca_do_agente })
  end

  def com_funcao(permissoes)
    pessoa = create(:user, account: account, role: :agent)
    pessoa.account_users.find_by(account: account).update!(custom_role: create(:custom_role, account: account, permissions: permissoes))
    pessoa
  end

  def acesso_gravado(comissao: nil)
    Autonomia::Agents::AcessoDaSeguradora.create!(account: account, agent: agente, seguradora: 'justos', login: 'corretora-teste',
                                                  senha: '12345678000190', estado: 'ok', comissao_percentual: comissao)
  end

  def chamou_a_justos
    a_request(:any, ->(uri) { %w[parceiro.exemplo.test api.justos.com.br].include?(uri.host) })
  end

  describe 'POST' do
    it 'login real aceito: grava broker_id e CNPJ (só dígitos) cifrados e a comissão; sem broker_id nem CNPJ na resposta',
       :aggregate_failures do
      post acesso_url, params: credenciais.merge(comissao_percentual: 15), headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(login).to have_been_requested.once
      expect(response.parsed_body).to include('estado' => 'ok', 'seguradora' => 'justos', 'login_dica' => 'co•••te',
                                              'comissao_percentual' => 15)
      expect(response.body).not_to include('corretora-teste', '12345678000190', '12.345.678')
      acesso = agente.reload.acesso_da_seguradora
      expect(acesso).to have_attributes(login: 'corretora-teste', senha: '12345678000190', seguradora: 'justos',
                                        estado: 'ok', comissao_percentual: 15)
      cru = ActiveRecord::Base.connection.select_one("SELECT login, senha FROM autonomia_acessos_da_seguradora WHERE id = #{acesso.id}")
      expect(cru['login']).not_to include('corretora-teste')
      expect(cru['senha']).not_to include('12345678000190')
    end

    it 'broker_id e CNPJ saem filtrados do log do Rails' do
      post acesso_url, params: credenciais, headers: admin.create_new_auth_token, as: :json

      expect(request.filtered_parameters).to include('broker_id' => '[FILTERED]', 'cnpj' => '[FILTERED]')
      expect(request.filtered_parameters.to_s).not_to include('corretora-teste', '12.345.678/0001-90')
    end

    it 'sem comissão: grava o acesso com a comissão nula e a resposta do administrador traz o padrão 10' do
      post acesso_url, params: credenciais, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to include('estado' => 'ok', 'comissao_percentual' => 10)
      expect(agente.reload.acesso_da_seguradora.comissao_percentual).to be_nil
    end

    it 'trocar o login sem mandar a comissão mantém a comissão gravada' do
      acesso_gravado(comissao: 20)

      post acesso_url, params: credenciais, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to include('estado' => 'ok', 'comissao_percentual' => 20)
      expect(agente.reload.acesso_da_seguradora.comissao_percentual).to eq(20)
    end

    it 'comissão 30: 422 comissao_fora_da_faixa sem chamar a Justos nem gravar', :aggregate_failures do
      post acesso_url, params: credenciais.merge(comissao_percentual: 30), headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('code' => 'comissao_fora_da_faixa', 'campo' => 'comissao_percentual',
                                              'error' => I18n.t('autonomia.contratados.recusa.comissao_fora_da_faixa'))
      expect(chamou_a_justos).not_to have_been_made
      expect(Autonomia::Agents::AcessoDaSeguradora.count).to eq(0)
    end

    it 'CNPJ só com pontuação: 422 acesso_incompleto no campo cnpj, sem chamar a Justos' do
      post acesso_url, params: { broker_id: 'corretora-teste', cnpj: './-' }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('code' => 'acesso_incompleto', 'campo' => 'cnpj')
      expect(chamou_a_justos).not_to have_been_made
    end

    # A Receita emite CNPJ com letras desde julho de 2026 (a Justos ainda precisa confirmar que aceita).
    it 'CNPJ com letras: vai à Justos e é gravado em maiúsculas, sem pontos, barra e traço', :aggregate_failures do
      login_com_letras = stub_request(:post, login_url)
                         .with(body: { 'token' => 'jwt-teste', 'brokerId' => 'corretora-teste', 'cpf_cnpj' => 'AB12CD34000184' })
                         .to_return(status: 200, body: { 'token' => 'bearer-teste' }.to_json)

      post acesso_url, params: { broker_id: 'corretora-teste', cnpj: 'ab.12c.d34/0001-84' }, headers: admin.create_new_auth_token,
                       as: :json

      expect(response).to have_http_status(:ok)
      expect(login_com_letras).to have_been_requested.once
      expect(agente.reload.acesso_da_seguradora.senha).to eq('AB12CD34000184')
    end

    it 'login recusado pela Justos: 200 recusado, sem comissão na resposta e nada gravado' do
      stub_request(:post, login_url).to_return(status: 401, body: '')

      post acesso_url, params: credenciais.merge(comissao_percentual: 15), headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('estado' => 'recusado', 'motivo' => 'acesso_recusado', 'seguradora' => 'justos')
      expect(response.parsed_body).not_to have_key('comissao_percentual')
      expect(Autonomia::Agents::AcessoDaSeguradora.count).to eq(0)
    end

    it 'função que gerencia os agentes não grava o acesso da Justos: 401' do
      post acesso_url, params: credenciais, headers: com_funcao(%w[autonomia_manage]).create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(chamou_a_justos).not_to have_been_made
    end
  end

  describe 'PATCH (comissão)' do
    it 'administrador grava 15 sem chamar a Justos', :aggregate_failures do
      acesso_gravado

      patch acesso_url, params: { comissao_percentual: 15 }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('estado' => 'ok', 'comissao_percentual' => 15)
      expect(response.body).not_to include('corretora-teste', '12345678000190')
      expect(agente.reload.acesso_da_seguradora).to have_attributes(comissao_percentual: 15, login: 'corretora-teste',
                                                                    senha: '12345678000190', estado: 'ok')
      expect(chamou_a_justos).not_to have_been_made
    end

    it 'comissão em texto de número inteiro também vale' do
      acesso_gravado

      patch acesso_url, params: { comissao_percentual: '20' }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(agente.reload.acesso_da_seguradora.comissao_percentual).to eq(20)
    end

    it 'agente com autonomia_manage sem ser administrador: 401 e a comissão fica', :aggregate_failures do
      acesso_gravado(comissao: 12)

      patch acesso_url, params: { comissao_percentual: 15 }, headers: com_funcao(%w[autonomia_manage]).create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      patch acesso_url, params: { comissao_percentual: 15 }, headers: agente_sem_funcao.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      expect(agente.reload.acesso_da_seguradora.comissao_percentual).to eq(12)
    end

    it 'fora da faixa, fração, texto ou ausente: 422 comissao_fora_da_faixa e a comissão fica', :aggregate_failures do
      acesso_gravado(comissao: 12)

      [9, 26, '15.5', 'quinze', nil].each do |pedido|
        patch acesso_url, params: { comissao_percentual: pedido }, headers: admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body).to include('code' => 'comissao_fora_da_faixa', 'campo' => 'comissao_percentual')
      end
      expect(agente.reload.acesso_da_seguradora.comissao_percentual).to eq(12)
    end

    it 'sem acesso gravado: 422 acesso_pendente no campo da comissão, sem criar linha' do
      patch acesso_url, params: { comissao_percentual: 15 }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('code' => 'acesso_pendente', 'campo' => 'comissao_percentual',
                                              'error' => I18n.t('autonomia.contratados.recusa.acesso_pendente'))
      expect(Autonomia::Agents::AcessoDaSeguradora.count).to eq(0)
    end

    it 'agente da Universal (fornecedor sem comissão): 422 indisponivel e nada gravado' do
      account.enable_features!('agente_seguro_viagem_universal', 'agente_ferramentas_prontas', 'agente_ferramentas_prontas_consultas')
      bia = contratado_em(account, marca.merge('modelo' => 'seguro_viagem_universal', 'nome_agente' => 'Bia'))
      Autonomia::Agents::AcessoDaSeguradora.create!(account: account, agent: bia, login: 'corretor.teste', senha: 'x1', estado: 'ok')

      patch "/api/v1/accounts/#{account.id}/autonomia/agents/#{bia.id}/acesso_da_seguradora",
            params: { comissao_percentual: 15 }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('code' => 'indisponivel', 'campo' => nil)
      expect(bia.reload.acesso_da_seguradora.comissao_percentual).to be_nil
    end

    it 'agente de outra conta: 404' do
      outro = contratado_em(outra_conta)

      patch "/api/v1/accounts/#{account.id}/autonomia/agents/#{outro.id}/acesso_da_seguradora",
            params: { comissao_percentual: 15 }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end

    it 'PUT no acesso não existe (só PATCH), para o Guia não listar outra escrita', :aggregate_failures do
      acesso_gravado(comissao: 12)
      caminho = "/api/v1/accounts/#{account.id}/autonomia/agents/#{agente.id}/acesso_da_seguradora"

      expect(Rails.application.routes.recognize_path(caminho, method: :patch))
        .to include(controller: 'api/v1/accounts/autonomia/agents/acesso_da_seguradora', action: 'update')
      expect { Rails.application.routes.recognize_path(caminho, method: :put) }.to raise_error(ActionController::RoutingError)
      put acesso_url, params: { comissao_percentual: 15 }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)
      expect(agente.reload.acesso_da_seguradora.comissao_percentual).to eq(12)
    end
  end

  describe 'GET' do
    it 'quem não é administrador não vê a comissão; o administrador vê', :aggregate_failures do
      acesso_gravado(comissao: 15)

      get acesso_url, headers: com_funcao(%w[autonomia_view]).create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('estado' => 'ok', 'login_dica' => 'co•••te')
      expect(response.parsed_body).not_to have_key('comissao_percentual')
      expect(response.body).not_to include('corretora-teste', '12345678000190')

      get acesso_url, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body).to include('comissao_percentual' => 15)
    end

    it 'jbuilder do agente: a comissão no acesso só para o administrador', :aggregate_failures do
      acesso_gravado(comissao: 15)

      get agent_url, headers: com_funcao(%w[autonomia_view]).create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig('contratado', 'acesso', 'estado')).to eq('ok')
      expect(response.parsed_body.dig('contratado', 'acesso')).not_to have_key('comissao_percentual')
      expect(response.body).not_to include('corretora-teste', '12345678000190')

      get agent_url, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body.dig('contratado', 'acesso', 'comissao_percentual')).to eq(15)
    end
  end
end
