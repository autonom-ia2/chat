require 'rails_helper'

# Um pedido que leva trinta idas ao modelo, cada uma mudando a conta (#4082). Tudo de verdade (job, laço, ferramenta, ação e
# retomada), menos a ida: o modelo de mentira faz uma etiqueta por vez.
RSpec.describe 'Guia: o pedido longo', type: :job do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:conversa) { Autonomia::Guide::Conversa.create!(account: conta, user: admin, titulo: 'etiquetas') }
  let(:pedido) { Autonomia::Guide::Pedido.abrir(account: conta, user: admin) }
  let!(:turno) { Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: pedido, pergunta: 'arruma as etiquetas', tela: 'home') }
  let(:pergunta) do
    { 'account_id' => conta.id, 'user_id' => admin.id, 'mensagem' => 'arruma as etiquetas', 'historico' => [], 'tela' => 'home',
      'locale' => 'pt_BR' }
  end
  let(:guia) do
    Autonomia::Agents::Agent.create!(account: conta, name: 'Guia', agent_type: 'custom', status: :active, enabled: false,
                                     instruction: 'Você é o Guia.', scaffold: Autonomia::Guide::Seed::GUIDE_SCAFFOLD,
                                     config: { 'system_key' => Autonomia::Guide::Seed::SYSTEM_KEY, 'with_knowledge' => false,
                                               'native_tool_slugs' => Autonomia::Guide::Seed::FERRAMENTAS })
  end
  let(:trinta) { Autonomia::Guide::Chat::MAX_RODADAS }
  let(:etiquetas) { (1..trinta).map { |numero| "etiqueta-#{numero}" } }
  let(:idas) { [] }
  # Em que ida o processo cai.
  let(:queda) { [] }

  before do
    Redis::Alfred.delete(Autonomia::Guide::Retomada::ABERTOS)
    allow(Autonomia::Guide::Retomada).to receive(:sleep)
    allow(Autonomia::Guide::Seed).to receive(:ready_agent_for).and_return(guia)
    allow(Crm::Ai::CredentialResolver).to receive(:new)
      .and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'chave-de-teste' }))
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_wrap_original do |original, **opcoes|
      original.call(**opcoes).tap do |cliente|
        allow(cliente).to receive(:post_responses).and_raise(Crm::Ai::ResponsesClient::Error, 'sem rede')
        allow(cliente).to receive(:ida) { |corpo, **| instance_double(HTTParty::Response, success?: true, parsed_response: modelo(corpo)) }
      end
    end
  end

  # Começa sempre do zero: é o pior caso da retomada, o de quem não lê o que já foi feito.
  def modelo(corpo)
    idas << corpo
    raise Interrupt if queda.include?(idas.size)
    return { 'output_text' => resposta, 'output' => [] } if corpo[:tools].blank?

    criar(corpo[:input].count { |item| item[:type] == 'function_call_output' } + 1)
  end

  def resposta
    { reply: 'Fiz trinta etiquetas. Falta o resto: diga "continua".', confidence: 1.0, should_handoff: false, handoff_reason: nil,
      used_snippet_ids: [], answered_from_knowledge: false }.to_json
  end

  def criar(numero)
    argumentos = { acao: 'POST labels', descricao: "Criei a etiqueta #{numero}.", corpo_json: { title: "etiqueta-#{numero}" }.to_json }
    { 'output' => [{ 'type' => 'function_call', 'name' => 'executar_acao', 'call_id' => "c#{numero}", 'arguments' => argumentos.to_json }] }
  end

  def rodar = Autonomia::Guide::ChatJob.perform_now(pedido, pergunta)

  def ultima_fala(corpo) = corpo[:input].last.then { |item| [item[:role], item[:content].pluck(:text).join] }

  it 'faz as trinta etapas e, no limite, sabe que parou antes do fim', :aggregate_failures do
    rodar

    expect(conta.labels.pluck(:title)).to match_array(etiquetas)
    expect(idas.size).to eq(trinta + 1)
    expect(idas.first(trinta).pluck(:tools)).to all(be_present)
    expect(idas.last[:tools]).to be_nil
    expect(ultima_fala(idas.last)).to eq(['developer', Autonomia::Guide::Chat::NO_LIMITE])
    expect(turno.reload).to have_attributes(status: 'done', resposta: include('Falta o resto'))
  end

  it 'na espera, quem abre o painel de novo vê quantas já ficaram prontas, antes e depois da queda', :aggregate_failures do
    queda << 16 << 20
    prontas = -> { Autonomia::Guide::Pedido.ler(pedido, account: conta, user: admin)['andamento']['feitos'] }

    expect { rodar }.to raise_error(Interrupt)
    expect(prontas.call).to eq('total' => 15, 'ultimos' => ['Criei a etiqueta 15.', 'Criei a etiqueta 14.', 'Criei a etiqueta 13.'])

    expect { rodar }.to raise_error(Interrupt)
    expect(prontas.call['total']).to eq(15)
  end

  it 'com um deploy no meio, termina as trinta sem repetir nenhuma', :aggregate_failures do
    queda << 16
    expect { rodar }.to raise_error(Interrupt)
    expect(conta.labels.count).to eq(15)

    travel(12.minutes) { rodar }

    expect(conta.labels.pluck(:title)).to match_array(etiquetas)
    expect(idas[16][:input].to_json).to include('JÁ FEITO: Criei a etiqueta 1.', 'JÁ FEITO: Criei a etiqueta 15.')
    expect(turno.reload.execucao.passos.pluck('frase')).to eq((1..trinta).map { |numero| "Criei a etiqueta #{numero}." })
    expect(turno).to have_attributes(status: 'done', resposta: include('Falta o resto'))
  end

  it 'quem diz "continua" fala com um Guia que lembra das trinta' do
    rodar

    lembranca = Autonomia::Guide::Memorias::Feitos.new(account: conta, user: admin).bloco

    expect((1..trinta).reject { |numero| lembranca.include?("Criei a etiqueta #{numero}. (feito)") }).to eq([])
  end

  it 'o prazo de recomeçar e o trabalho mais longo cabem na validade do pedido, com folga para a resposta final' do
    longo = Autonomia::Guide::Retomada::PRAZO + Autonomia::Guide::Chat::MAX_SEGUNDOS.seconds
    final = Crm::Ai::ResponsesClient::REQUEST_TIMEOUT.seconds * (Crm::Ai::ResponsesClient::MAX_RETRIES + 1)

    expect(longo + final).to be < Autonomia::Guide::Pedido::VALIDADE
  end
end
