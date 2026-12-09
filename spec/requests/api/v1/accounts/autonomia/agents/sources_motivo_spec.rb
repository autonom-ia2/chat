require 'rails_helper'

# #3532 — a lista de materiais leva o motivo estável e o que faltou, para a tela escolher a frase e o passo.
RSpec.describe 'Autonomia sources - motivo', type: :request do
  let(:account) { create(:account, internal_attributes: { 'autonomia_agents_enabled' => true }) }
  let(:administrator) { create(:user, account: account, role: :administrator) }
  let(:agent) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'support', mode: :guided,
                                     status: :draft, enabled: false, actuation: :external)
  end

  around do |example|
    with_modified_env AUTONOMIA_AGENTS_ENABLED: 'true' do
      example.run
    end
  end

  it 'sends the reason of a site that refused the reading and the missing items of a weak material' do
    agent.sources.create!(account: account, source_type: 'link', reference: 'https://loja.com.br', status: :failed,
                          error: 'http_error: 403 Forbidden')
    agent.sources.create!(account: account, source_type: 'link', reference: 'https://loja.com.br/sobre', status: :ready,
                          review_status: 'accepted', review_label: 'fraca',
                          metadata: { Autonomia::Agents::Source::FALTOU => %w[precos prazos] })

    get "/api/v1/accounts/#{account.id}/autonomia/agents/#{agent.id}/sources", headers: administrator.create_new_auth_token

    expect(response).to have_http_status(:ok)
    fontes = response.parsed_body['payload']
    por_endereco = fontes.index_by { |fonte| fonte['reference'] }
    expect(por_endereco['https://loja.com.br']['motivo']).to eq('site_fechado')
    expect(por_endereco['https://loja.com.br/sobre']['motivo']).to eq('aceito_com_aviso')
    expect(por_endereco['https://loja.com.br/sobre']['review']['faltou']).to eq(%w[precos prazos])
  end
end
