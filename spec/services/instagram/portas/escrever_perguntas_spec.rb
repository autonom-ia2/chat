require 'rails_helper'

# A IA que escreve as perguntas prontas (#4012), com a chave da própria conta. O cliente da OpenAI é o de verdade, com o HTTP
# simulado.
RSpec.describe Instagram::Portas::EscreverPerguntas do
  around do |example|
    with_modified_env CRM_KANBAN_ENABLED: 'true', CRM_AI_ENABLED: 'true' do
      example.run
    end
  end

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:inbox) { create(:channel_instagram, account: account).inbox }
  let(:url) { 'https://api.openai.com/v1/responses' }

  def com_chave
    allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
    create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account, settings: { 'api_key' => 'chave-de-teste' })
  end

  def ia_escreve(perguntas)
    corpo = perguntas.is_a?(String) ? perguntas : { questions: perguntas }.to_json
    stub_request(:post, url).to_return(
      status: 200, headers: { 'Content-Type' => 'application/json' },
      body: { id: 'resp_1', output_text: corpo, usage: { input_tokens: 500, output_tokens: 80 } }.to_json
    )
  end

  it 'sem a chave da conta, nem chama a IA', :aggregate_failures do
    expect(described_class.new(inbox)).not_to be_disponivel
    expect(described_class.new(inbox).call).to eq([])
    expect(a_request(:post, url)).not_to have_been_made
  end

  it 'escreve com o que o agente da caixa sabe', :aggregate_failures do
    com_chave
    agente = Autonomia::Agents::Agent.create!(account: account, name: 'Clara', agent_type: 'custom', instruction: 'Vendemos vestidos de festa.')
    allow(Instagram::Portas::QuemResponde).to receive(:new).and_return(instance_double(Instagram::Portas::QuemResponde, agente: agente))
    ia_escreve(['Tem vestido longo?'])

    expect(described_class.new(inbox).call(outras_que_nao: ['Quanto custa?'])).to eq(['Tem vestido longo?'])
    expect(a_request(:post, url).with { |req| ['Vendemos vestidos de festa.', 'Quanto custa?'].all? { |texto| req.body.include?(texto) } })
      .to have_been_made.once
  end

  it 'fica só com o que serve: até quatro, sem repetir, no tamanho', :aggregate_failures do
    com_chave
    ia_escreve([' Tem  vaga? ', 'Tem vaga?', 'a' * 81, '', 'b' * 60, 'c', 'd', 'e'])

    expect(described_class.new(inbox).call).to eq(['Tem vaga?', 'b' * 60, 'c', 'd'])
    expect(described_class.new(inbox).call(encurtar: ['Tem vaga?'])).to eq(['Tem vaga?', 'c', 'd', 'e'])
  end

  it 'a IA fora do ar ou uma resposta quebrada vira lista vazia, sem subir', :aggregate_failures do
    com_chave
    ia_escreve('não é json')
    expect(described_class.new(inbox).call).to eq([])

    stub_request(:post, url).to_timeout
    expect(described_class.new(inbox).call).to eq([])
  end
end
