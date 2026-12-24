require 'rails_helper'

# #4082 — a 1ª ida de cada pergunta era paga inteira. O que é igual em toda pergunta (ferramentas, formato, instrução e a
# lista de leituras) vem primeiro e termina numa marca de cache. Olha o corpo que sai para a OpenAI: uma letra diferente
# ali, e o começo é cobrado de novo em toda pergunta. Se este arquivo falhar, tire o que varia do começo do pedido.
# rubocop:disable RSpec/DescribeClass
RSpec.describe 'Guia: a parte fixa do pedido' do
  let(:url) { 'https://api.openai.com/v1/responses' }
  let(:conta) { create(:account, name: 'Oficina do Zé') }
  let(:ana) { create(:user, account: conta, role: :administrator, name: 'Ana') }
  let(:bruno) { create(:user, account: conta, role: :agent, name: 'Bruno') }
  let(:corpos) { [] }

  before do
    allow(Resolv).to receive(:getaddresses).with('api.openai.com').and_return(['104.18.1.1'])
    allow(Crm::Ai::CredentialResolver).to receive(:new)
      .and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'chave-de-teste' }))
    allow(Autonomia::Guide::Seed).to receive(:ready_agent_for) { |da_conta| guia_de(da_conta) }
    allow(Autonomia::Agents::Retriever).to receive(:new)
      .and_return(instance_double(Autonomia::Agents::Retriever, retrieve: []))
    resposta = { reply: 'ok', confidence: 1.0, should_handoff: false, handoff_reason: nil, used_snippet_ids: [], answered_from_knowledge: false }
    stub_request(:post, url).to_return do |pedido|
      corpos << JSON.parse(pedido.body)
      { body: { output_text: resposta.to_json, output: [] }.to_json, headers: { 'Content-Type' => 'application/json' } }
    end
  end

  def guia_de(da_conta)
    Autonomia::Agents::Agent.find_or_create_by!(account: da_conta, name: 'Guia da Plataforma') do |agente|
      agente.assign_attributes(agent_type: 'custom', status: :active, enabled: false, actuation: :internal,
                               instruction: Autonomia::Guide::Seed.instrucao_para, scaffold: Autonomia::Guide::Seed::GUIDE_SCAFFOLD,
                               config: { 'system_key' => Autonomia::Guide::Seed::SYSTEM_KEY, 'with_knowledge' => false,
                                         'native_tool_slugs' => Autonomia::Guide::Seed::FERRAMENTAS })
    end
  end

  def perguntar(user, fala, hora:, account: conta, **)
    travel_to(Time.zone.parse(hora)) { Autonomia::Guide::Chat.new(account: account, user: user, message: fala, **).perform }
    corpos.last
  end

  # O corpo sem a conversa, e a instrução com a lista de leituras: tudo o que vem antes da primeira marca de cache.
  def parte_fixa(corpo)
    instrucao, dados = corpo['input']
    JSON.generate([corpo.except('input', 'prompt_cache_key'), instrucao, dados['role'], dados['content'].first])
  end

  def tela_da_ana
    { 'rota' => 'inbox_dashboard', 'aberto' => [{ 'recurso' => 'contacts', 'id' => conta.contacts.create!(name: 'Carla').id }] }
  end

  def anotar(texto, dono) = Autonomia::Guide::Memoria.create!(account: conta, user: dono, autor_id: ana.id, texto: texto)

  def duas_pessoas_perguntam
    anotar('Fala curto comigo', ana)
    historico = [{ role: 'user', content: 'oi' }, { role: 'assistant', content: 'Olá!' }]
    [perguntar(ana, 'cria a etiqueta vip', hora: '2026-12-24 09:00', route_context: 'inbox_dashboard', tela: tela_da_ana, history: historico),
     perguntar(bruno, 'quantas caixas eu tenho?', hora: '2027-03-02 18:47', route_context: 'home')]
  end

  it 'é a mesma, byte a byte, com outra pessoa, hora, tela, conversa e pergunta', :aggregate_failures do
    da_ana, do_bruno = duas_pessoas_perguntam

    expect(parte_fixa(do_bruno).b).to eq(parte_fixa(da_ana).b)
    expect(do_bruno['prompt_cache_key']).to eq(da_ana['prompt_cache_key'])
    expect(da_ana['tools'].size).to be >= Autonomia::Guide::Seed::FERRAMENTAS.size
    expect(parte_fixa(da_ana)).not_to include('Ana', 'Oficina do Zé', '2026', 'Carla', 'etiqueta vip', 'Fala curto')
  end

  it 'em outra conta também é a mesma: só a chave de cache muda', :aggregate_failures do
    outra = create(:account)
    da_ana = perguntar(ana, 'oi', hora: '2026-12-24 09:00')
    da_outra = perguntar(create(:user, account: outra, role: :administrator), 'oi', hora: '2026-12-24 09:00', account: outra)

    expect(parte_fixa(da_outra).b).to eq(parte_fixa(da_ana).b)
    expect(da_outra['prompt_cache_key']).not_to eq(da_ana['prompt_cache_key'])
  end

  it 'as anotações vêm depois da lista, na parte delas, e só essa parte muda com quem pergunta', :aggregate_failures do
    anotar('Cliente grande é VIP', nil)
    da_ana, do_bruno = duas_pessoas_perguntam
    partes = [da_ana, do_bruno].map { |corpo| corpo['input'].second['content'] }

    expect(partes.map { |parte| parte.pluck('prompt_cache_breakpoint') }).to all(eq([{ 'mode' => 'explicit' }] * 2))
    expect(partes.first.second['text']).to include('Cliente grande é VIP', 'Fala curto comigo')
    expect(partes.second.second['text']).to include('Cliente grande é VIP')
    expect(partes.second.second['text']).not_to include('Fala curto comigo')
    expect(corpos.to_json.scan('prompt_cache_breakpoint').size).to eq(4)
  end
end
# rubocop:enable RSpec/DescribeClass
