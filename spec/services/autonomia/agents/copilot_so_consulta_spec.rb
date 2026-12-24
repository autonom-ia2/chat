require 'rails_helper'

# #4165: pedir uma sugestão de resposta não grava em outro sistema nem gera cobrança. O agente sugere com o que é só
# consulta; o atendimento e o Testar seguem com todas as ferramentas dele.
RSpec.describe Autonomia::Agents::Copilot do
  let(:conta) { conta_da_fase2 }
  let(:agente) { criar_principal(conta) }
  let(:aviso) { Autonomia::Agents::Tools::SoConsulta::AVISO }
  let(:idas) { [] }

  before do
    allow(Autonomia::Agents::Tools::HttpExecutor).to receive(:new)
      .and_return(instance_double(Autonomia::Agents::Tools::HttpExecutor, call: { ok: true }.to_json))
    allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(instance_double(Crm::Ai::CredentialResolver, resolve: 'ai-credential'))
    cliente = instance_double(Crm::Ai::ResponsesClient)
    allow(cliente).to receive(:create_with_tool_executor) do |**kwargs, &executor|
      idas << kwargs
      nomes = nomes_das_ferramentas(kwargs)
      # O modelo insiste na que grava, esteja ela na lista ou não, e consulta o ajudante quando pode.
      executor.call([{ 'name' => 'registrar_pedido', 'call_id' => 'c1', 'arguments' => '{}' }])
      ajudante = nomes.find { |nome| nome.start_with?('consultar_regras') }
      executor.call([{ 'name' => ajudante, 'call_id' => 'c2', 'arguments' => { 'pedido' => 'registra' }.to_json }]) if ajudante
      { text: resposta.to_json }
    end
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
  end

  def resposta
    { reply: 'Oi! Já vejo isso.', confidence: 0.9, should_handoff: false, handoff_reason: nil, used_snippet_ids: [],
      answered_from_knowledge: false, resposta: 'A franquia é 5%.', dados_faltando: [] }
  end

  def nomes_das_ferramentas(kwargs) = Array(kwargs[:tools]).filter_map { |ferramenta| ferramenta[:name] }

  def http!(dono, slug, metodo)
    Autonomia::Agents::Tool.create!(account: conta, agent: dono, name: slug.humanize, slug: slug, http_method: metodo,
                                    endpoint_url: "https://api.example.com/#{slug}", param_schema: [])
  end

  def sugerir = described_class.new(agent: agente, message: 'registra meu pedido').suggest

  it 'consulta, não grava fora, e a sugestão sai com o agente avisado', :aggregate_failures do
    http!(agente, 'registrar_pedido', 'POST')
    http!(agente, 'ver_estoque', 'GET')

    expect(sugerir.raw_reply).to eq('Oi! Já vejo isso.')

    expect(nomes_das_ferramentas(idas.sole)).to include('ver_estoque')
    expect(nomes_das_ferramentas(idas.sole)).not_to include('registrar_pedido')
    expect(idas.sole[:input].to_s).to include(aviso)
    expect(Autonomia::Agents::Tools::HttpExecutor).not_to have_received(:new)
  end

  it 'não oferece a consulta paga', :aggregate_failures do
    ligar_premium(conta)
    paga = pronta_ja_incluida(Autonomia::FerramentasProntas::Catalogo.premium.first.chave, conta: conta, agente: agente)

    sugerir

    expect(nomes_das_ferramentas(idas.sole)).not_to include(paga.slug)
    expect(idas.sole[:input].to_s).to include(aviso)
  end

  it 'o ajudante consultado para a sugestão também não grava fora', :aggregate_failures do
    ajudante = criar_ajudante(conta)
    http!(ajudante, 'registrar_pedido', 'POST')
    vincular(agente, ajudante)

    sugerir

    do_ajudante = idas.last
    expect(idas.size).to eq(2)
    expect(nomes_das_ferramentas(do_ajudante)).not_to include('registrar_pedido')
    expect(do_ajudante[:input].to_s).to include(aviso)
    expect(Autonomia::Agents::Tools::HttpExecutor).not_to have_received(:new)
  end

  it 'para o agente que só consulta, nada muda' do
    http!(agente, 'ver_estoque', 'GET')

    sugerir

    expect(idas.sole[:input].to_s).not_to include(aviso)
  end

  it 'na conversa com o copiloto, em que a pessoa pede por escrito, ele segue com todas', :aggregate_failures do
    http!(agente, 'registrar_pedido', 'POST')

    described_class.new(agent: agente, message: 'registra este pedido').suggest(so_consulta: false)

    expect(nomes_das_ferramentas(idas.sole)).to include('registrar_pedido')
    expect(idas.sole[:input].to_s).not_to include(aviso)
  end

  it 'o Testar continua com a ferramenta que grava' do
    http!(agente, 'registrar_pedido', 'POST')

    Autonomia::Agents::Playground.new(agent: agente, message: 'registra meu pedido').run

    expect(nomes_das_ferramentas(idas.sole)).to include('registrar_pedido')
  end
end
