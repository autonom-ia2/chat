require 'rails_helper'

# Regra do Rodrigo (25/12/2026, #4082): o Guia vê tudo o que a pessoa vê. Quem barra é a permissão dela, na plataforma.
# rubocop:disable RSpec/DescribeClass
RSpec.describe 'Guia: vê tudo o que a pessoa vê' do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:consulta) { Autonomia::Guide::Consulta.new(account: conta, user: admin) }
  let(:catalogo) { consulta.catalogo }

  def ler(params, quem: admin)
    operador = Autonomia::Guide::Contexto.new(account: conta, user: quem)
    Autonomia::Agents::Tools::Native::GuiaLeitura.new(agent: nil, params: params, operador: operador).call
  end

  def json(texto) = JSON.parse(texto.split(' [NOTA INTERNA').first)

  it 'o que está na tela entra na leitura, mesmo quando só a pessoa faz', :aggregate_failures do
    expect(catalogo).to include('conversations/:conversation_id/busca', 'conversations/:conversation_id/seguro_com_a_equipe',
                                'autonomia/agents/:agent_id/plano', 'autonomia/agents/:agent_id/plano/historico',
                                'autonomia/ferramentas_prontas/experimentar/:pedido', 'calls/agora')
    expect(catalogo).to include('v2/reports/summary', 'v2/reports/bot_metrics', 'v2/live_reports/conversation_metrics')
  end

  it 'fica de fora o endereço assinado de arquivo, o que não tem tela e o próprio Guia', :aggregate_failures do
    expect(catalogo).not_to include(*Autonomia::Guide::ForaDaLeitura::RECURSOS)
    expect(catalogo).not_to include('relacionamentos/seguros/:id/pdf', 'autonomia/agents/:agent_id/sources/:source_id/file')
    expect(catalogo.select { |recurso| recurso.start_with?('autonomia/guide') }).to eq([])
  end

  it 'o que usa a mão da pessoa, ele vê e não faz', :aggregate_failures do
    expect(catalogo).to include('waha_calls/ativa', 'autonomia/agents/:agent_id/acesso_da_seguradora')
    expect(Autonomia::Guide::Acoes.new(account: conta, user: admin).catalogo)
      .not_to include('POST waha_calls', 'POST autonomia/agents/:agent_id/acesso_da_seguradora')
  end

  it 'a permissão continua sendo a da pessoa' do
    comum, = create_crm_agent(account: conta)

    expect(ler({ 'recurso' => 'v2/reports/summary', 'parametros_json' => { type: 'account' }.to_json }, quem: comum))
      .to include('não tem acesso')
  end

  it 'nos relatórios, o dia vira o começo dele no fuso da conta, e o último entra inteiro', :aggregate_failures do
    conta.update!(reporting_timezone: 'America/Sao_Paulo')
    enviados = Autonomia::Guide::PeriodoDosRelatorios.preencher('v2/reports/summary', { 'since' => '2026-12-01', 'until' => '2026-12-25' }, conta)

    expect(Time.zone.at(enviados['since'].to_i)).to eq(Time.zone.parse('2026-12-01T03:00:00Z'))
    expect(Time.zone.at(enviados['until'].to_i)).to eq(Time.zone.parse('2026-12-26T03:00:00Z'))
    expect(enviados['timezone_offset']).to eq('-3.0')
  end

  it 'a lista que não cabe numa leitura é lida até o fim, sem falta nem repetição', :aggregate_failures do
    itens = (1..150).map { |n| { id: n, name: "Contato #{n}", about: 'x' * 400 } }
    interna = instance_double(Autonomia::Guide::ChamadaInterna)
    allow(Autonomia::Guide::ChamadaInterna).to receive(:new).and_return(interna)
    allow(interna).to receive(:chamar) do
      Autonomia::Guide::ChamadaInterna::Resposta.new(codigo: '200', corpo: { payload: itens, meta: { count: 150 } }.to_json)
    end
    pedido = { 'recurso' => 'contacts', 'campos' => %w[id name about] }
    primeira = ler(pedido)
    partes = primeira.split('Esta é a parte 1 de ').last.to_i
    lidos = (1..partes).flat_map { |parte| json(ler(pedido.merge('parte' => parte.to_s))) }

    expect(primeira).to include('são 150 no total', '`parte` 2')
    expect(primeira.length).to be <= Autonomia::Agents::Tools::Native::GuiaLeitura::TETO
    expect(lidos.pluck('id')).to eq((1..150).to_a)
  end

  it 'a leitura inteira chega ao modelo pelo motor da resposta, e a do atendimento segue com o tamanho dela', :aggregate_failures do
    motor = Autonomia::Agents::Answerer.allocate
    bound = instance_double(Autonomia::Agents::Tools::Bound, max_saida: Autonomia::Agents::Tools::Native::GuiaLeitura::MAX_SAIDA)
    allow(motor).to receive_messages(executar_chamada: 'x' * 24_000, registrar_chamada: nil)
    chamadas = %w[ler_da_conta outra].map { |nome| { 'name' => nome, 'call_id' => nome } }
    saidas = motor.send(:saidas_das_chamadas, chamadas, {}, { 'ler_da_conta' => bound }, {})

    expect(saidas.map { |saida| saida[:output].length }).to eq([24_000, 8_000])
  end

  it 'a ferramenta do Guia não passa pelo corte das ferramentas de atendimento', :aggregate_failures do
    ferramenta = Autonomia::Agents::Tools::Bound.new(agent: nil, native: Autonomia::Agents::Tools::Native::GuiaLeitura)
    do_atendimento = Autonomia::Agents::Tools::Bound.new(agent: nil, native: Class.new(Autonomia::Agents::Tools::Native::Base))

    expect(ferramenta.cabendo('x' * 24_000).length).to eq(24_000)
    expect(do_atendimento.cabendo('x' * 24_000).length).to eq(8_000)
  end

  it 'e quem monta a conversa com o modelo também não a corta' do
    leitura = Autonomia::Agents::Tools::Native::GuiaLeitura
    allow(leitura).to receive(:available_for?).and_return(true)
    allow(leitura).to receive(:new).and_return(instance_double(leitura, call: 'x' * 24_000))
    agente = Autonomia::Agents::Agent.create!(account: conta, name: 'Guia', agent_type: 'custom', status: :active, enabled: true,
                                              instruction: 'Guia.',
                                              config: { 'with_knowledge' => false, 'native_tool_slugs' => [leitura.slug],
                                                        'system_key' => Autonomia::Guide::Seed::SYSTEM_KEY })
    saidas = nil
    allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(instance_double(Crm::Ai::CredentialResolver, resolve: 'ai-credential'))
    cliente = instance_double(Crm::Ai::ResponsesClient)
    allow(cliente).to receive(:create_with_tool_executor) do |**_opcoes, &executar|
      saidas = executar.call([{ 'name' => leitura.slug, 'call_id' => 'c1', 'arguments' => '{}' }])
      { text: { reply: 'Li.', confidence: 1, should_handoff: false, handoff_reason: nil, used_snippet_ids: [],
                answered_from_knowledge: true }.to_json }
    end
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)

    Autonomia::Agents::Answerer.new(agent: agente, query: 'leia', trust_instruction: true).answer

    expect(saidas.first[:output].length).to eq(24_000)
  end
end
# rubocop:enable RSpec/DescribeClass
