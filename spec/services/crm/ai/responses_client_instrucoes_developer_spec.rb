require 'rails_helper'

# #3582 — no gpt-6.2-sol o `instructions` do topo vai DEPOIS do `input` e fica fora do cache de prompt. Para os modelos de
# INSTRUCOES_COMO_DEVELOPER a instrução vai como 1ª mensagem `developer` do input; os outros modelos seguem como antes.
RSpec.describe Crm::Ai::ResponsesClient do
  let(:url) { 'https://api.openai.com/v1/responses' }
  let(:cliente) { described_class.new(credential: { api_key: 'k' }, feature: 'agente_resposta') }
  let(:developer) { { 'role' => 'developer', 'content' => [{ 'type' => 'input_text', 'text' => 'instrução' }] } }
  let(:usuario) { { 'role' => 'user', 'content' => [{ 'type' => 'input_text', 'text' => 'oi' }] } }

  before do
    allow(Resolv).to receive(:getaddresses).with('api.openai.com').and_return(['104.18.1.1'])
    stub_request(:post, url).to_return(body: { output_text: 'ok', output: [] }.to_json, headers: { 'Content-Type' => 'application/json' })
  end

  def corpos
    lista = []
    expect(WebMock).to(have_requested(:post, url).at_least_once.with { |request| lista << JSON.parse(request.body) })
    lista
  end

  it 'no gpt-6.2-sol, a instrução é a 1ª mensagem developer e o corpo não leva instructions', :aggregate_failures do
    cliente.create(model: 'gpt-6.2-sol', instructions: 'instrução', input: 'oi', schema: { type: 'object' }, reasoning_effort: 'medium')

    corpo = corpos.sole
    expect(corpo).not_to have_key('instructions')
    expect(corpo['input']).to eq([developer, usuario])
    expect(corpo).to include('model' => 'gpt-6.2-sol', 'reasoning' => { 'effort' => 'medium' },
                             'prompt_cache_key' => 'agente_resposta', 'store' => false)
    expect(corpo.dig('text', 'format', 'type')).to eq('json_schema')
  end

  it 'no gpt-6.2-sol, um input em lista fica inteiro e na ordem, depois da instrução' do
    entrada = [{ role: 'developer', content: [{ type: 'input_text', text: 'memória' }] },
               { role: 'user', content: [{ type: 'input_text', text: 'oi' }] }]

    cliente.create(model: 'gpt-6.2-sol', instructions: 'instrução', input: entrada)

    expect(corpos.sole['input']).to eq([developer, *JSON.parse(entrada.to_json)])
  end

  it 'em outro modelo, o corpo é o de antes: instructions no topo e o input sem a instrução' do
    cliente.create(model: 'gpt-6-luna', instructions: 'instrução', input: 'oi')

    corpo = corpos.sole
    expect(corpo['instructions']).to eq('instrução')
    expect(corpo['input']).to eq([usuario])
  end

  it 'no laço de ferramentas, cada rodada leva a instrução uma vez só, no começo', :aggregate_failures do
    pedindo = { 'output' => [{ 'type' => 'function_call', 'name' => 'ler', 'call_id' => 'c1', 'arguments' => '{}' }] }
    enviados = []
    respostas = [pedindo]
    allow(cliente).to receive(:post_responses) do |body, **|
      enviados << body
      instance_double(HTTParty::Response, success?: true, parsed_response: respostas.shift || { 'output_text' => 'ok', 'output' => [] })
    end

    cliente.create_with_tool_executor(model: 'gpt-6.2-sol', instructions: 'instrução', input: 'oi', schema: nil,
                                      tools: [{ type: 'function', name: 'ler' }]) do |_calls|
      [{ type: 'function_call_output', call_id: 'c1', output: 'lido' }]
    end

    expect(enviados.size).to eq(2)
    enviados.each do |body|
      expect(body).not_to have_key(:instructions)
      expect(body[:input].first).to eq(role: 'developer', content: [{ type: 'input_text', text: 'instrução' }])
      expect(body[:input].count { |item| item.is_a?(Hash) && item[:role] == 'developer' }).to eq(1)
    end
    expect(enviados.last[:input].last).to include(type: 'function_call_output', call_id: 'c1')
  end
end
