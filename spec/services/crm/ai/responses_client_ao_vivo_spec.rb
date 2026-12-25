require 'rails_helper'

# A resposta chegando enquanto o modelo escreve (#4083). O HTTP é o de verdade (webmock): o que se mede aqui é ler os
# eventos e devolver o mesmo que a ida de sempre.
RSpec.describe Crm::Ai::ResponsesClient do
  let(:url) { 'https://api.openai.com/v1/responses' }
  let(:cliente) { described_class.new(credential: { api_key: 'chave-de-teste', source: 'spec' }) }
  let(:ferramentas) { [{ type: 'function', name: 'ler_da_conta' }] }
  let(:ouvinte) { ouvinte_que_anota }

  def ouvinte_que_anota
    Class.new do
      def avisos = @avisos ||= []
      def nova_rodada = avisos << :rodada
      def nova_mensagem(comentario: false) = avisos << (comentario ? :comentario : :mensagem)
      def ferramenta(nome) = avisos << nome
      def argumentos(pedaco) = avisos << { campos: pedaco }
      def texto(pedaco) = avisos << [pedaco]
    end.new
  end

  def eventos(*lista)
    { body: lista.map { |evento| "event: #{evento['type']}\ndata: #{evento.to_json}\n\n" }.join,
      headers: { 'Content-Type' => 'text/event-stream; charset=utf-8' } }
  end

  def pedaco(texto) = { 'type' => 'response.output_text.delta', 'delta' => texto }

  def completa(texto)
    { 'type' => 'response.completed',
      'response' => { 'id' => 'r1', 'status' => 'completed', 'usage' => { 'input_tokens' => 3 },
                      'output' => [{ 'type' => 'message', 'content' => [{ 'type' => 'output_text', 'text' => texto }] }] } }
  end

  def pedindo_ferramenta
    chamada = { 'type' => 'function_call', 'name' => 'ler_da_conta', 'call_id' => 'c1', 'arguments' => '{}' }
    [{ 'type' => 'response.output_item.added', 'item' => chamada },
     { 'type' => 'response.function_call_arguments.delta', 'delta' => '{}' },
     { 'type' => 'response.completed', 'response' => { 'id' => 'r0', 'status' => 'completed', 'output' => [chamada] } }]
  end

  def perguntar(**extra)
    cliente.create_with_tool_executor(model: 'm', instructions: 'i', input: 'oi', schema: nil, tools: ferramentas,
                                      max_rodadas: 3, **extra) do |chamadas|
      chamadas.map { |chamada| { type: 'function_call_output', call_id: chamada['call_id'], output: 'ok' } }
    end
  end

  before { allow(cliente).to receive(:sleep) }

  it 'o que o modelo disse antes de terminar não entra na resposta' do
    mensagem = ->(texto, fase) { { 'type' => 'message', 'phase' => fase, 'content' => [{ 'type' => 'output_text', 'text' => texto }] } }
    saida = [mensagem.call('{"reply":"Vou olhar."}', 'commentary'), mensagem.call('{"reply":"São 12."}', 'final_answer')]
    stub_request(:post, url).to_return(eventos({ 'type' => 'response.completed',
                                                 'response' => { 'id' => 'r1', 'status' => 'completed', 'output' => saida } }))

    expect(perguntar(ouvinte: ouvinte)[:text]).to eq('{"reply":"São 12."}')
  end

  it 'avisa a ferramenta quando o modelo a pede, os campos dela e o texto em pedaços, e devolve a resposta inteira', :aggregate_failures do
    pedido = stub_request(:post, url).to_return(eventos(*pedindo_ferramenta)).then.to_return(
      eventos({ 'type' => 'response.output_item.added', 'item' => { 'type' => 'message' } }, pedaco('Olá, '), pedaco('João'), completa('Olá, João'))
    )

    resultado = perguntar(ouvinte: ouvinte)

    expect(resultado).to include(text: 'Olá, João', response_id: 'r1', usage: { 'input_tokens' => 3 })
    expect(ouvinte.avisos).to eq([:rodada, 'ler_da_conta', { campos: '{}' }, :rodada, :mensagem, ['Olá, '], ['João']])
    expect(pedido.with { |ida| JSON.parse(ida.body)['stream'] == true }).to have_been_requested.twice
  end

  it 'sem ouvinte, o pedido sai como sempre' do
    pedido = stub_request(:post, url).with { |ida| !JSON.parse(ida.body).keys.intersect?(%w[stream stream_options]) }
                                     .to_return(body: { output_text: 'ok' }.to_json, headers: { 'Content-Type' => 'application/json' })

    perguntar

    expect(pedido).to have_been_requested.once
  end

  it 'o consumo é anotado uma vez só, mesmo com uma tentativa cortada no meio' do
    conta = create(:account)
    anotando = described_class.new(credential: { api_key: 'chave-de-teste', source: 'spec' }, account: conta, feature: 'guia')
    allow(anotando).to receive(:sleep)
    allow(Crm::Ai::UsageRecorder).to receive(:record)
    stub_request(:post, url).to_return(eventos(pedaco('Olá'))).then.to_return(eventos(completa('Olá!')))

    anotando.create_with_tool_executor(model: 'm', instructions: 'i', input: 'oi', schema: nil, tools: ferramentas, ouvinte: ouvinte) { [] }

    esperado = { account: conta, feature: 'guia', usage: { 'input_tokens' => 3 } }
    expect(Crm::Ai::UsageRecorder).to have_received(:record).once.with(hash_including(esperado))
  end

  it 'a conexão que fecha no meio é refeita, e o texto recomeça', :aggregate_failures do
    stub_request(:post, url).to_return(eventos(pedaco('Olá'))).then.to_return(eventos(pedaco('Olá!'), completa('Olá!')))

    expect(perguntar(ouvinte: ouvinte)[:text]).to eq('Olá!')
    expect(ouvinte.avisos).to eq([:rodada, ['Olá'], :rodada, ['Olá!']])
  end

  it 'a falha do lado da OpenAI no meio do caminho também é refeita' do
    falha = { 'type' => 'response.failed', 'response' => { 'error' => { 'code' => 'server_error', 'message' => 'x' } } }
    stub_request(:post, url).to_return(eventos(falha)).then.to_return(eventos(completa('ok')))

    expect(perguntar(ouvinte: ouvinte)[:text]).to eq('ok')
  end

  it 'o erro do pedido não se repete e chega com o código da OpenAI', :aggregate_failures do
    falha = { 'type' => 'response.failed', 'response' => { 'error' => { 'code' => 'invalid_prompt', 'message' => 'x' } } }
    pedido = stub_request(:post, url).to_return(eventos(falha))

    expect { perguntar(ouvinte: ouvinte) }.to raise_error(described_class::Error) { |erro| expect(erro.code).to eq('invalid_prompt') }
    expect(pedido).to have_been_requested.once
  end

  # A chave da conta pode não ter permissão para receber aos poucos: a pessoa recebe a resposta mesmo assim.
  it 'a chave que não pode receber aos poucos recebe a resposta inteira, e a ida seguinte já sai assim', :aggregate_failures do
    recusa = { error: { message: 'verify', type: 'invalid_request_error', param: 'stream', code: 'unsupported_value' } }
    aos_poucos = stub_request(:post, url).with { |ida| JSON.parse(ida.body)['stream'] }
                                         .to_return(status: 400, body: recusa.to_json, headers: { 'Content-Type' => 'application/json' })
    inteira = stub_request(:post, url).with { |ida| !JSON.parse(ida.body).key?('stream') }.to_return(
      { body: pedindo_ferramenta.last['response'].to_json, headers: { 'Content-Type' => 'application/json' } },
      { body: { output_text: 'ok' }.to_json, headers: { 'Content-Type' => 'application/json' } }
    )

    expect(perguntar(ouvinte: ouvinte)[:text]).to eq('ok')
    expect(aos_poucos).to have_been_requested.once
    expect(inteira).to have_been_requested.twice
  end

  it 'o endereço que ignora o pedido de receber aos poucos também serve' do
    stub_request(:post, url).to_return(body: { output_text: 'ok' }.to_json, headers: { 'Content-Type' => 'application/json' })

    expect(perguntar(ouvinte: ouvinte)[:text]).to eq('ok')
  end

  it 'um 200 que não dá para ler se repete, em vez de derrubar o turno' do
    stub_request(:post, url).to_return(body: '<html>', headers: { 'Content-Type' => 'text/html' }).then.to_return(eventos(completa('ok')))

    expect(perguntar(ouvinte: ouvinte)[:text]).to eq('ok')
  end

  it 'a resposta que já chegou inteira vale, mesmo que a conexão caia depois', :aggregate_failures do
    http = instance_double(Net::HTTPOK, code: '200')
    allow(http).to receive(:[]).with('content-type').and_return('text/event-stream')
    allow(HTTParty).to receive(:post) do |*_, **_, &receber|
      receber.call(HTTParty::ResponseFragment.new(eventos(completa('pronta'))[:body], http, nil))
      raise Net::ReadTimeout
    end

    expect(perguntar(ouvinte: ouvinte)).to include(text: 'pronta', usage: { 'input_tokens' => 3 })
    expect(HTTParty).to have_received(:post).once
  end

  describe described_class::LeituraAoVivo do
    it 'junta o acento cortado entre dois pedaços da rede' do
      leitura = described_class.new(ouvinte)
      bytes = "data: #{pedaco('ação').to_json}\r\n\r\n".b
      corte = bytes.index("\xA7".b)
      http = instance_double(Net::HTTPOK, code: '200')
      allow(http).to receive(:[]).with('content-type').and_return('text/event-stream')

      [bytes[0...corte], bytes[corte..]].each do |parte|
        leitura.receber(HTTParty::ResponseFragment.new(parte, http, nil))
      end

      expect(ouvinte.avisos).to eq([['ação']])
    end
  end
end
