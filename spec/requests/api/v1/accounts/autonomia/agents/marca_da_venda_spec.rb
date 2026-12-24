require 'rails_helper'

# #4010: a marca da atendente que nasceu do "Começar a vender" só o servidor grava. Forjada, faria um agente da conta passar a conversa
# para a equipe quando a venda para.
RSpec.describe 'Autonomia agent sale mark', type: :request do
  let(:account) { create(:account, internal_attributes: { 'autonomia_agents_enabled' => true }) }
  let(:headers) { create(:user, account: account, role: :administrator).create_new_auth_token }
  let(:caminho) { "/api/v1/accounts/#{account.id}/autonomia/agents" }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true') { example.run }
  end

  it 'criar com a marca forjada não a grava' do
    corpo = { agent: { name: 'Ana', agent_type: 'custom', mode: 'manual', instruction: 'Atenda.', config: { 'venda' => 'forjada' } } }
    post caminho, headers: headers, as: :json, params: corpo

    expect(response).to have_http_status(:created)
    expect(Autonomia::Agents::Agent.find(response.parsed_body['id']).config).not_to have_key('venda')
  end

  it 'editar não troca nem apaga a marca, e ela não sai na resposta', :aggregate_failures do
    agente = Autonomia::Agents::Agent.create!(account: account, name: 'Ana', agent_type: 'custom', config: { 'venda' => 'original' })

    patch "#{caminho}/#{agente.id}", headers: headers, as: :json, params: { agent: { name: 'Ana 2', config: { 'venda' => 'forjada' } } }

    expect(response).to have_http_status(:success)
    expect(agente.reload).to have_attributes(name: 'Ana 2')
    expect(agente.config['venda']).to eq('original')
    expect(response.body).not_to include('original')
  end
end
