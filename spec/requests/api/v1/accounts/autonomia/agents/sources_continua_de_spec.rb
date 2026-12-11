require 'rails_helper'

# #3540 — "Mandar o resto em outro arquivo": o arquivo novo aponta o material deste agente que foi lido em parte
# (`source[continua_de]`), e o cartão do que ficou de fora daquele sai (Material::Problemas#paginas_de_fora).
RSpec.describe 'Autonomia sources - o resto de um arquivo lido em parte', type: :request do
  let(:account) { create(:account, internal_attributes: { 'autonomia_agents_enabled' => true }) }
  let(:administrator) { create(:user, account: account, role: :administrator) }
  let(:agent) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'support', mode: :guided,
                                     status: :draft, enabled: false, actuation: :external)
  end
  let(:url) { "/api/v1/accounts/#{account.id}/autonomia/agents/#{agent.id}/sources" }

  around do |example|
    with_modified_env AUTONOMIA_AGENTS_ENABLED: 'true' do
      example.run
    end
  end

  def enviar(continua_de, conteudo = "Plano 31 | R$ 310,00\n")
    arquivo = Rack::Test::UploadedFile.new(StringIO.new(conteudo), 'text/plain', original_filename: 'final.txt')
    post url, params: { source: { source_type: 'txt', reference: 'final.txt', continua_de: continua_de }, file: arquivo },
              headers: administrator.create_new_auth_token
  end

  it 'points the new file to the material of this agent only, and shows it to the screen', :aggregate_failures do
    origem = agent.sources.create!(account: account, source_type: 'txt', reference: 'tabela.txt', status: :ready)
    de_outro = Autonomia::Agents::Agent.create!(account: account, name: 'Outra', agent_type: 'support')
                                       .sources.create!(account: account, source_type: 'txt', reference: 'tabela.txt', status: :ready)

    enviar(origem.id)
    expect(response).to have_http_status(:created)
    expect(response.parsed_body.dig('payload', 'metadata', 'continua_de')).to eq(origem.id)
    expect(Autonomia::Agents::Source.last.metadata['continua_de']).to eq(origem.id)

    enviar(de_outro.id)
    expect(response).to have_http_status(:created)
    expect(Autonomia::Agents::Source.last.metadata).not_to have_key('continua_de')
  end

  # O mesmo arquivo de antes seria lido até o mesmo ponto: a tela diz o que mandar no lugar.
  it 'refuses the same file sent again as the rest', :aggregate_failures do
    origem = agent.sources.create!(account: account, source_type: 'txt', reference: 'tabela.txt', status: :ready)
    origem.file.attach(io: StringIO.new("Plano 1 | R$ 10,00\n"), filename: 'tabela.txt', content_type: 'text/plain')

    expect { enviar(origem.id, "Plano 1 | R$ 10,00\n") }.not_to change(Autonomia::Agents::Source, :count)
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['error']).to eq(I18n.t('autonomia.source.mesmo_arquivo'))
  end

  it 'speaks of slides when the same file is a presentation' do
    origem = agent.sources.create!(account: account, source_type: 'pptx', reference: 'deck.pptx', status: :ready)
    origem.file.attach(io: StringIO.new("Plano 1 | R$ 10,00\n"), filename: 'deck.pptx', content_type: 'text/plain')

    enviar(origem.id, "Plano 1 | R$ 10,00\n")
    expect(response.parsed_body['error']).to eq(I18n.t('autonomia.source.mesmo_arquivo_slides'))
  end
end
