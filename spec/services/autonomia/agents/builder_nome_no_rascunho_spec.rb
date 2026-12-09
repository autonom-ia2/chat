require 'rails_helper'

# #3547 — o nome que o dono disse ou aceitou vai para o rascunho no turno em que o Construtor o ouve (a tela, a lista e
# quem reabre a conversa veem o nome antes do fechamento). Um turno sem nome nunca apaga o que já está lá, e agente já
# fechado não é tocado por aqui.
RSpec.describe Autonomia::Agents::Builder do
  include ModelosDeRamoHelper

  let(:account) { create(:account) }
  let(:thread) { Autonomia::Agents::BuildThread.create!(account: account) }
  let(:opcoes_de_inicio) { { type: 'support', with_knowledge: false } }
  let(:fake_client) { instance_double(Crm::Ai::ResponsesClient) }
  let(:respostas) { { nome_enxuta: 'Clara', nome_completa: 'Clara', fechar: false } }
  # Métodos, não `let`: cada chamada ao modelo lê as respostas do turno (o teste as muda entre turnos).
  def lean_payload
    { 'name' => respostas[:nome_enxuta], 'agent_type' => 'support', 'needs_more_info' => !respostas[:fechar],
      'next_question' => respostas[:fechar] ? '' : 'Qual o horário de atendimento?',
      'user_asked_to_close' => respostas[:fechar], 'canal_pedido' => 'nenhum' }
  end

  def full_payload
    {
      'name' => respostas[:nome_completa], 'agent_type' => 'support', 'instruction' => 'Instrução completa.',
      'scaffold' => 'andaime', 'human_card' => 'Atende os clientes da loja.', 'greeting' => 'Oi!',
      'fallback_message' => 'Vou verificar.', 'handoff_rule' => 'Passa para humano.', 'starter_questions' => [],
      'tone' => 'cordial', 'guardrails' => [], 'voice' => 'feminina', 'needs_more_info' => !respostas[:fechar],
      'next_question' => respostas[:fechar] ? '' : 'Mais alguma coisa?', 'user_asked_to_close' => respostas[:fechar],
      'canal_pedido' => 'nenhum'
    }
  end

  before do
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(fake_client)
    allow(fake_client).to receive(:create) do |**kwargs|
      lean = kwargs[:input].last[:content].first[:text] == described_class::LEAN_TURN_NOTE
      { text: (lean ? lean_payload : full_payload).to_json, usage: { 'output_tokens' => 100 }, tools_used: [] }
    end
    thread.persist_start_options!(**opcoes_de_inicio)
    thread.append_message!('user', 'Quero um agente para a minha loja. Pode chamar de Clara.')
    thread.save!
  end

  def run_turn(fala = nil, conversa: thread)
    if fala
      conversa.append_message!('user', fala)
      conversa.save!
    end
    # Um Construtor por turno, como o job faz.
    builder = described_class.new(account: account, build_thread: conversa)
    allow(builder).to receive(:credential).and_return({ api_key: 'chave-de-teste' })
    with_modified_env(AI_WEB_SEARCH_ENABLED: 'false') { builder.run!(conversa.begin_build!) }
    conversa.reload
  end

  it 'saves the name on the draft as soon as the owner says it' do
    expect(run_turn.agent.name).to eq('Clara')
    expect(thread.agent).to be_draft
  end

  it 'keeps the name when a later turn comes without one' do
    run_turn
    respostas[:nome_enxuta] = ''
    expect(run_turn('Abre das 9h às 18h.').agent.name).to eq('Clara')
  end

  it 'keeps the name at closing when the closing call comes without one, instead of the default' do
    run_turn
    respostas.merge!(nome_enxuta: '', nome_completa: '', fechar: true)
    expect(run_turn('Pode fechar.').agent.name).to eq('Clara')
  end

  # Gravar o nome não passa pelas validações do agente: outra que reprove não faz o nome se perder em silêncio.
  it 'saves the name even when another field of the draft would fail validation' do
    run_turn
    thread.agent.update_columns(tone: 'x' * (Autonomia::Agents::Agent::MAX_TONE_LENGTH + 1))
    respostas[:nome_enxuta] = 'Duda'
    expect(run_turn('Na verdade, chama de Duda.').agent.reload.name).to eq('Duda')
  end

  # Duas abas no mesmo rascunho: o turno da conversa antiga que termina por último não desfaz o nome da nova.
  context 'when two conversations of the same draft run at the same time' do
    let(:rascunho) do
      Autonomia::Agents::Agent.create!(account: account, name: described_class::NOME_PROVISORIO, agent_type: 'support',
                                       mode: :guided, status: :draft, enabled: false)
    end
    let(:nova) { Autonomia::Agents::BuildThread.create!(account: account, agent: rascunho) }

    before do
      thread.update!(agent: rascunho)
      nova.persist_start_options!(**opcoes_de_inicio)
      nova.append_message!('user', 'Pode chamar de Duda.')
      nova.save!
    end

    it 'keeps the name of the newer conversation when the older one finishes last' do
      expect(nova.id).to be > thread.id
      respostas[:nome_enxuta] = 'Duda'
      run_turn(conversa: nova)
      respostas[:nome_enxuta] = 'Clara'
      run_turn
      expect(rascunho.reload.name).to eq('Duda')
    end
  end

  it 'leaves the draft with the temporary name while no name was given' do
    respostas[:nome_enxuta] = ''
    expect(run_turn.agent.name).to eq(described_class::NOME_PROVISORIO)
  end

  context 'when the agent was already closed' do
    let(:agente) do
      Autonomia::Agents::Agent.create!(account: account, name: 'Duda', agent_type: 'support', mode: :guided, status: :draft,
                                       enabled: false, instruction: 'Instrução fechada da Duda.')
    end

    before { thread.update!(agent: agente) }

    it 'does not rename it from an interview turn' do
      respostas.merge!(nome_enxuta: 'Outro', nome_completa: 'Outro')
      expect(run_turn('Muda o horário.').agent.name).to eq('Duda')
    end

    # O ajuste fora do piloto que fecha sem name mantém o nome atual, e não o padrão do tipo.
    it 'keeps the current name when an adjustment outside the pilot closes without one' do
      expect(Autonomia::Agents::Fase2.ligada?(account)).to be(false)
      respostas.merge!(nome_enxuta: '', nome_completa: '', fechar: true)
      expect(run_turn('Muda o horário e pode fechar.').agent.name).to eq('Duda')
    end
  end

  # Modelo pronto do ramo (#2881): sem nome dado na entrevista, o fechamento usa o nome padrão do modelo, não o provisório.
  context 'when the conversation comes from a ready-made model' do
    # A conta libera os modelos ANTES de a conversa nascer (como na produção): o `before` deste contexto roda depois
    # do de fora, que já cria a conversa, e aí a marca do modelo não seria gravada no início dela.
    let(:thread) do
      liberar_modelos(account)
      conversa_com_modelo(account)
    end
    let(:opcoes_de_inicio) { { type: 'custom', with_knowledge: false, modelo: 'seguro_garantia' } }

    around { |example| com_pacotes_ligados { example.run } }

    it 'closes with the default name of the model when no name was given' do
      expect(thread.state).to have_key(Autonomia::Agents::ModelosDeRamo::Marca::CHAVE)
      respostas[:nome_enxuta] = ''
      expect(run_turn.agent.name).to eq(described_class::NOME_PROVISORIO)

      respostas.merge!(nome_completa: '', fechar: true)
      expect(run_turn('Pode criar.').agent.name).to eq(modelo_de_ramo('seguro_garantia').nome_padrao)
    end
  end

  # A sugestão do Construtor ("posso chamar de…?") sem resposta do dono não é nome: o campo name fica vazio até ele
  # aceitar. Quem decide é o modelo; aqui só a direção que ele recebe nas duas chamadas.
  it 'tells the model that name carries only the name the owner said or accepted' do
    expect(described_class::LEAN_TURN_NOTE).to include('name (só o nome que o usuário disse ou aceitou)')
    expect(described_class::MOTHER_INSTRUCTION).to include('O campo name leva só o nome que o usuário disse ou aceitou')
  end
end
