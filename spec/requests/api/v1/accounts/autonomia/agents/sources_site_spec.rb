require 'rails_helper'

# #3543 — o site colado pela API, com a flag rag_site_todo: nasce com a lista de páginas vazia (a tela mostra o domínio
# desde o "Lendo…"); o "Ler as que faltaram" aponta o site de origem; o "Usar só a página que colei" e o "Ler o site todo"
# ficam guardados para a leitura.
RSpec.describe 'Autonomia sources - site lido inteiro', type: :request do
  let(:account) { create(:account, internal_attributes: { 'autonomia_agents_enabled' => true }) }
  let(:administrator) { create(:user, account: account, role: :administrator) }
  let(:agent) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'support', mode: :guided,
                                     status: :draft, enabled: false, actuation: :external)
  end
  let(:url) { "/api/v1/accounts/#{account.id}/autonomia/agents/#{agent.id}/sources" }
  let(:site) { 'https://loja.com.br/' }

  around do |example|
    with_modified_env AUTONOMIA_AGENTS_ENABLED: 'true' do
      example.run
    end
  end

  before { account.enable_features!('rag_site_todo') }

  def colar(**extra)
    post url, params: { source: { source_type: 'link', reference: site, external_link: site, **extra } },
              headers: administrator.create_new_auth_token, as: :json
  end

  it 'starts the site with an empty list of pages, which the screen reads already while reading' do
    colar

    expect(response).to have_http_status(:created)
    expect(response.parsed_body.dig('payload', 'metadata', 'site')).to eq('lidas' => [])
    expect(Autonomia::Agents::Source.last.metadata['site']).to eq('lidas' => [])
  end

  it 'points "read the ones left out" to the origin site of this agent only', :aggregate_failures do
    origem = agent.sources.create!(account: account, source_type: 'link', reference: site, status: :ready)
    de_outro = Autonomia::Agents::Agent.create!(account: account, name: 'Outra', agent_type: 'support')
                                       .sources.create!(account: account, source_type: 'link', reference: site, status: :ready)

    colar(continua_de: origem.id)
    expect(Autonomia::Agents::Source.last.metadata['site']).to eq('lidas' => [], 'continua_de' => origem.id)

    colar(continua_de: de_outro.id)
    expect(Autonomia::Agents::Source.last.metadata['site']).to eq('lidas' => [])
  end

  it 'keeps the site as before with the flag off' do
    account.disable_features!('rag_site_todo')

    colar

    expect(Autonomia::Agents::Source.last.metadata).not_to have_key('site')
  end

  it 'keeps the choice of only the pasted page, and a reading of the person is never the retry by itself' do
    fonte = agent.sources.create!(account: account, source_type: 'link', reference: site, status: :ready,
                                  metadata: { 'site' => { 'lidas' => [], 'total' => 12, 'tentativa_sozinha' => true } })

    post "#{url}/#{fonte.id}/resync", params: { so_a_colada: true }, headers: administrator.create_new_auth_token, as: :json

    expect(response).to have_http_status(:accepted)
    expect(fonte.reload.metadata['site']).to eq('lidas' => [], 'total' => 12, 'so_a_colada' => true)
    expect(Autonomia::Agents::Knowledge::IngestJob).to have_been_enqueued.with(fonte.id)
  end
end
