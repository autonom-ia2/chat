require 'rails_helper'

# #3719 PR 2 — o aceite e a parada da cobrança do agente contratado pela API da página dele. Aceitar e parar é só do
# administrador da conta (decisão 6); ler, de quem vê os agentes.
RSpec.describe 'Autonomia agente contratado: plano e cobrança', type: :request do
  let(:account) { create(:account, internal_attributes: { 'autonomia_agents_enabled' => true }) }
  let(:outra_conta) { create(:account, internal_attributes: { 'autonomia_agents_enabled' => true }) }
  let(:admin) { create(:user, :administrator, account: account, name: 'Ana Souza') }
  let(:com_funcao) do
    pessoa = create(:user, account: account, role: :agent)
    pessoa.account_users.find_by(account: account)
          .update!(custom_role: create(:custom_role, account: account, permissions: %w[autonomia_view autonomia_manage]))
    pessoa
  end
  let(:marca) { { 'modelo' => 'seguro_viagem_universal', 'nome_agente' => 'Bia', 'nome_corretora' => 'Corretora Exemplo' } }
  let(:agente) { contratado_em(account) }
  let(:plano_url) { "/api/v1/accounts/#{account.id}/autonomia/agents/#{agente.id}/plano" }

  around { |example| with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true') { example.run } }

  before do
    [account, outra_conta].each do |conta|
      marcar_corretora!(conta)
      conta.enable_features!('agente_seguro_viagem_universal')
    end
    agente.update_columns(created_at: 3.days.ago) # rubocop:disable Rails/SkipsModelValidations
  end

  def contratado_em(conta)
    Autonomia::Agents::Agent.create!(account: conta, name: 'Bia', agent_type: 'sdr', instruction: 'retrato',
                                     config: { 'contratado' => marca })
  end

  def ler(quem)
    get plano_url, headers: quem.create_new_auth_token, as: :json
    response.parsed_body['payload']
  end

  it 'o administrador lê o plano com a janela de aceitar, e aceita com a versão dela' do
    janela = ler(admin).dig('janelas', 'aceitar')
    expect(janela).to include('titulo', 'itens', 'botao', 'registro', 'versao')
    expect(janela).not_to have_key('registro_do_toque')

    post "#{plano_url}/aceitar", params: { versao: janela['versao'] }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.dig('payload', 'aceite')).to include('por' => 'Ana Souza')
    expect(Autonomia::AceiteDeAgente.where(account_id: account.id).count).to eq(1)
  end

  # #3849: a recusa diz que nada mudou e quem decide, pelo nome, no idioma da conta ("e", nunca o "and" do Rails).
  it 'a recusa de quem não administra diz quem decide, pelo nome' do
    admin
    post "#{plano_url}/aceitar", params: { versao: 'qualquer' }, headers: com_funcao.create_new_auth_token, as: :json
    expect(response.parsed_body['message']).to eq(
      I18n.t('autonomia.planos_de_agente.errors.somente_administrador', quem: 'Ana Souza')
    )

    create(:user, :administrator, account: account, name: 'Bruno Lima')
    account.update!(locale: 'pt_BR')
    post "#{plano_url}/parar", params: { versao: 'qualquer' }, headers: com_funcao.create_new_auth_token, as: :json
    expect(response.parsed_body['message']).to include('Ana Souza e Bruno Lima')
  end

  it 'quem não administra lê quem resolve, sem janelas, e não aceita nem para (403)' do
    admin
    expect(ler(com_funcao)).to include('janelas' => {}, 'pode_mudar' => false, 'quem_resolve' => ['Ana Souza'])

    post "#{plano_url}/aceitar", params: { versao: 'qualquer' }, headers: com_funcao.create_new_auth_token, as: :json
    expect(response).to have_http_status(:forbidden)
    expect(response.parsed_body).to include('error' => 'somente_administrador')

    post "#{plano_url}/parar", params: { versao: 'qualquer' }, headers: com_funcao.create_new_auth_token, as: :json
    expect(response).to have_http_status(:forbidden)
    expect(Autonomia::AceiteDeAgente.count).to eq(0)

    get "#{plano_url}/historico", headers: com_funcao.create_new_auth_token, as: :json
    expect(response).to have_http_status(:forbidden)
  end

  it 'a janela mudou: 409 com o estado de agora, para a tela mostrar a janela nova' do
    post "#{plano_url}/aceitar", params: { versao: 'v1:aceitar:velha' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:conflict)
    expect(response.parsed_body).to include('error' => 'aviso_mudou')
    expect(response.parsed_body.dig('payload', 'janelas', 'aceitar', 'versao')).to be_present
  end

  it 'nada a parar: 422' do
    post "#{plano_url}/parar", params: { versao: 'qualquer' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body).to include('error' => 'nada_a_parar')
  end

  it 'aceitar e depois parar aparecem no histórico, do mais novo para o mais antigo' do
    post "#{plano_url}/aceitar", params: { versao: ler(admin).dig('janelas', 'aceitar', 'versao') },
                                 headers: admin.create_new_auth_token, as: :json
    post "#{plano_url}/parar", params: { versao: ler(admin).dig('janelas', 'parar', 'versao') },
                               headers: admin.create_new_auth_token, as: :json

    get "#{plano_url}/historico", headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['historico'].pluck('acao')).to eq(%w[parou aceitou])
  end

  it 'agente de outra conta: 404' do
    outro = contratado_em(outra_conta)

    get "/api/v1/accounts/#{account.id}/autonomia/agents/#{outro.id}/plano", headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:not_found)
  end

  # #3719 PR 3a: o Agente de Cotação entra na mesma API, só com plano (a conta de antes da oferta não tem cobrança).
  describe 'o Agente de Cotação' do
    let(:lia) do
      Autonomia::Agents::Agent.create!(account: account, name: 'Lia', agent_type: 'insurance_quote').tap do |criado|
        criado.update_columns(created_at: 3.days.ago) # rubocop:disable Rails/SkipsModelValidations
      end
    end
    let(:url_da_lia) { "/api/v1/accounts/#{account.id}/autonomia/agents/#{lia.id}/plano" }

    it 'sem plano: 404' do
      get url_da_lia, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end

    it 'com o plano: o administrador lê os dias grátis com a janela de aceitar' do
      Autonomia::PlanosDeAgente.comecar!(account: account, agente: 'agente_de_cotacao', origem: 'oferta', gratis_desde: lia.created_at)

      get url_da_lia, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig('payload', 'janelas', 'aceitar')).to include('titulo', 'versao')
    end
  end
end
