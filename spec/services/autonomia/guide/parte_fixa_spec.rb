require 'rails_helper'

# #4082 — a 1ª ida de cada pergunta era paga inteira. O que é igual em toda pergunta (ferramentas, formato, instrução e a
# lista de leituras) vem primeiro e termina numa marca de cache. Olha o corpo que sai para a OpenAI: uma letra diferente
# ali, e o começo é cobrado de novo em toda pergunta. Se este arquivo falhar, tire o que varia do começo do pedido.
# rubocop:disable RSpec/DescribeClass
RSpec.describe 'Guia: a parte fixa do pedido' do
  let(:url) { 'https://api.openai.com/v1/responses' }
  let(:conta) { create(:account, name: 'Oficina do Zé') }
  let(:iracema) { create(:user, account: conta, role: :administrator, name: 'Iracema') }
  let(:ubiratan) { create(:user, account: conta, role: :agent, name: 'Ubiratan') }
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
                               instruction: Autonomia::Guide::Seed.instrucao_para(da_conta), scaffold: Autonomia::Guide::Seed::GUIDE_SCAFFOLD,
                               config: { 'system_key' => Autonomia::Guide::Seed::SYSTEM_KEY, 'with_knowledge' => false,
                                         'native_tool_slugs' => Autonomia::Guide::Seed::FERRAMENTAS })
    end
  end

  # O pedido desta pergunta: se ela não saiu, nil, e não o da pergunta de antes.
  def perguntar(user, fala, hora:, account: conta, **)
    ja_enviados = corpos.size
    travel_to(Time.zone.parse(hora)) { Autonomia::Guide::Chat.new(account: account, user: user, message: fala, **).perform }
    corpos.drop(ja_enviados).last
  end

  it 'toda ferramenta do Guia pede a frase para quem espera, e a busca na internet segue como é', :aggregate_failures do
    ferramentas = perguntar(iracema, 'oi', hora: '2026-12-24 09:00')['tools'].group_by { |ferramenta| ferramenta['type'] }

    expect(ferramentas['function'].pluck('name')).to include('ler_da_conta', 'executar_acao', 'mostrar_tela')
    expect(ferramentas['function'].map { |ferramenta| ferramenta['parameters'].values_at('required', 'properties').map(&:to_a) })
      .to all(satisfy { |exigidos, campos| exigidos.first == 'fala' && campos.first.first == 'fala' })
    expect(ferramentas.except('function').values.flatten).to all(satisfy { |ferramenta| ferramenta['parameters'].nil? })
  end

  # O corpo sem a conversa, e a instrução com a lista de leituras: tudo o que vem antes da primeira marca de cache.
  def parte_fixa(corpo)
    instrucao, dados = corpo['input']
    JSON.generate([corpo.except('input', 'prompt_cache_key'), instrucao, dados['role'], dados['content'].first])
  end

  def de_outra_conta(outra)
    perguntar(create(:user, account: outra, role: :administrator), 'oi', hora: '2026-12-24 09:00', account: outra)
  end

  def corretora(nome)
    nicho = Autonomia::Agents::Nicho
    create(:account, name: nome).tap do |conta_dela|
      conta_dela.update!(internal_attributes: { nicho::NICHO_KEY => 'seguros', nicho::PERFIL_KEY => 'corretora' })
    end
  end

  def tela_da_iracema
    { 'rota' => 'inbox_dashboard', 'aberto' => [{ 'recurso' => 'contacts', 'id' => conta.contacts.create!(name: 'Carla').id }] }
  end

  def anotar(texto, dono) = Autonomia::Guide::Memoria.create!(account: conta, user: dono, autor_id: iracema.id, texto: texto)

  def duas_pessoas_perguntam
    anotar('Fala curto comigo', iracema)
    historico = [{ role: 'user', content: 'oi' }, { role: 'assistant', content: 'Olá!' }]
    [perguntar(iracema, 'cria a etiqueta vip', hora: '2026-12-24 09:00', route_context: 'inbox_dashboard', tela: tela_da_iracema, history: historico),
     perguntar(ubiratan, 'quantas caixas eu tenho?', hora: '2027-03-02 18:47', route_context: 'home')]
  end

  it 'é a mesma, byte a byte, com outra pessoa, hora, tela, conversa e pergunta', :aggregate_failures do
    da_iracema, do_ubiratan = duas_pessoas_perguntam

    expect(parte_fixa(do_ubiratan).b).to eq(parte_fixa(da_iracema).b)
    expect(do_ubiratan['prompt_cache_key']).to eq(da_iracema['prompt_cache_key'])
    expect(da_iracema['tools'].size).to be >= Autonomia::Guide::Seed::FERRAMENTAS.size
    expect(parte_fixa(da_iracema)).not_to include('Iracema', 'Oficina do Zé', '2026', 'Carla', 'etiqueta vip', 'Fala curto')
  end

  it 'em outra conta também é a mesma, com a mesma chave: a pergunta de uma deixa quente a da outra', :aggregate_failures do
    da_iracema = perguntar(iracema, 'oi', hora: '2026-12-24 09:00')
    da_outra = de_outra_conta(create(:account, name: 'Padaria Sol'))

    expect(parte_fixa(da_outra).b).to eq(parte_fixa(da_iracema).b)
    expect([da_iracema, da_outra].pluck('prompt_cache_key')).to eq(%w[guia guia])
  end

  # O vocabulário do segmento entra na instrução, igual para todas as contas dele.
  it 'entre contas do mesmo segmento é a mesma, sem dado de nenhuma', :aggregate_failures do
    with_modified_env(AUTONOMIA_PACOTES_ENABLED: 'true') do
      uma, outra = ['Seguros Sol', 'Seguros Lua'].map { |nome| de_outra_conta(corretora(nome)) }

      expect(parte_fixa(outra).b).to eq(parte_fixa(uma).b)
      expect(parte_fixa(uma)).not_to eq(parte_fixa(perguntar(iracema, 'oi', hora: '2026-12-24 09:00')))
      expect(parte_fixa(uma)).not_to include('Seguros Sol')
    end
  end

  # Três marcas nossas e a automática: o teto da OpenAI é de quatro por pedido.
  it 'as anotações vêm por último, na parte delas, e cada parte tem a sua marca', :aggregate_failures do
    anotar('Cliente grande é VIP', nil)
    da_iracema, do_ubiratan = duas_pessoas_perguntam
    partes = [da_iracema, do_ubiratan].map { |corpo| corpo['input'].second['content'] }

    expect(partes.map { |parte| parte.pluck('prompt_cache_breakpoint') }).to all(eq([{ 'mode' => 'explicit' }] * 3))
    expect(partes.first.third['text']).to include('Cliente grande é VIP', 'Fala curto comigo')
    expect(partes.second.third['text']).to include('Cliente grande é VIP')
    expect(partes.second.third['text']).not_to include('Fala curto comigo')
    expect(corpos.to_json.scan('prompt_cache_breakpoint').size).to eq(6)
  end

  # A lista muda com a permissão e os recursos da conta, e por isso tem a própria parte, depois do catálogo.
  it 'a lista de explicações é a mesma entre pessoas da mesma permissão e não traz dado de ninguém', :aggregate_failures do
    outra_admin = create(:user, account: conta, role: :administrator, name: 'Jussara')
    das_admins = [iracema, outra_admin].map { |pessoa| perguntar(pessoa, 'oi', hora: '2026-12-24 09:00') }
    listas = das_admins.map { |corpo| corpo['input'].second['content'].second['text'] }

    expect(listas.first).to start_with('[TODAS AS EXPLICAÇÕES DA PLATAFORMA')
    expect(listas.uniq.size).to eq(1)
    expect(listas.first).not_to include('Iracema', 'Oficina do Zé')
  end
end
# rubocop:enable RSpec/DescribeClass
