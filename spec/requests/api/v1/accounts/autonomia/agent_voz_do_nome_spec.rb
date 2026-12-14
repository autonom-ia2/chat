require 'rails_helper'

# #3622 — a gaveta "Foto e nome" troca o nome pelo PATCH do agente, e a voz acompanha; o aviso da voz sai na resposta
# (`voz`). A escolha da voz pela API é da pessoa, e o aviso se dispensa sem mexer na voz.
RSpec.describe 'Autonomia agent voice follows the name', type: :request do
  let(:account) { create(:account, internal_attributes: { 'autonomia_agents_enabled' => true }) }
  let(:administrator) { create(:user, account: account, role: :administrator) }
  let!(:agent) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Clara', agent_type: 'custom', mode: :guided,
                                     instruction: 'Atenda o cliente.', config: { 'voice' => 'feminina' })
  end
  let(:url) { "/api/v1/accounts/#{account.id}/autonomia/agents/#{agent.id}" }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true') { example.run }
  end

  before { allow(Autonomia::Agents::VozDoNome).to receive(:avaliar).and_return('masculina') }

  def patch_agent(body)
    patch url, params: { agent: body }, headers: administrator.create_new_auth_token, as: :json
  end

  it 'renomear Clara para Victor troca a voz e a resposta traz o aviso' do
    patch_agent(name: 'Victor')

    expect(response).to have_http_status(:success)
    expect(response.parsed_body['voz']).to eq('genero' => 'masculina', 'origem' => 'nome',
                                              'aviso' => { 'tipo' => 'trocou', 'voz' => 'masculina' })
    expect(agent.reload.config['voice']).to eq('masculina')
  end

  it 'salvar sem trocar o nome não chama o modelo da voz' do
    patch_agent(greeting: 'Olá!')

    expect(response).to have_http_status(:success)
    expect(Autonomia::Agents::VozDoNome).not_to have_received(:avaliar)
  end

  it 'a voz escolhida pela API fica como escolha da pessoa' do
    patch_agent(config: { voice: 'masculina' })

    expect(response.parsed_body['voz']).to eq('genero' => 'masculina', 'origem' => 'pessoa', 'aviso' => nil)
    expect(agent.reload.config).to include('voice' => 'masculina', 'voz_origem' => 'pessoa')
  end

  it 'dispensar o aviso tira o aviso e deixa a voz' do
    patch_agent(name: 'Victor')
    patch_agent(config: { voz_aviso: nil })

    expect(response.parsed_body['voz']).to eq('genero' => 'masculina', 'origem' => 'nome', 'aviso' => nil)
    expect(agent.reload.config).not_to have_key('voz_aviso')
  end

  it 'a API não escreve a origem nem o aviso' do
    patch_agent(config: { voz_origem: 'pessoa', voz_aviso: { tipo: 'trocou', voz: 'masculina', nome: 'Clara' } })

    expect(agent.reload.config.keys).not_to include('voz_origem', 'voz_aviso')
  end
end
