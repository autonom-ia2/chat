require 'rails_helper'

# #3547 (PR B) — na criação, as respostas prontas saem do mesmo modelo que escreve a pergunta, em toda pergunta e em
# toda conta (sem depender do piloto). O código só filtra tamanho e quantidade; sem pergunta, nenhuma.
RSpec.describe Autonomia::Agents::Builder do
  let(:account) { create(:account) }
  let(:thread) { Autonomia::Agents::BuildThread.create!(account: account) }
  let(:fake_client) { instance_double(Crm::Ai::ResponsesClient) }
  let(:longa) { 'a' * (Autonomia::Agents::Builder::OpcoesDeResposta::MAX_CHARS + 1) }
  let(:respostas) { { fechar: false, opcoes: ['Auto e residencial', 'Vida e saúde', longa] } }

  # Métodos, não `let`: cada chamada ao modelo lê as respostas do turno.
  def lean_payload
    { 'name' => '', 'agent_type' => 'support', 'needs_more_info' => !respostas[:fechar],
      'next_question' => respostas[:fechar] ? '' : 'Quais tipos de seguro o agente vai atender?',
      'user_asked_to_close' => respostas[:fechar], 'canal_pedido' => 'nenhum', 'opcoes_de_resposta' => respostas[:opcoes] }
  end

  def full_payload
    {
      'name' => 'Clara', 'agent_type' => 'support', 'instruction' => 'Instrução completa.', 'scaffold' => 'andaime',
      'human_card' => 'Atende os clientes da corretora.', 'greeting' => 'Oi!', 'fallback_message' => 'Vou verificar.',
      'handoff_rule' => 'Passa para humano.', 'starter_questions' => [], 'tone' => 'cordial', 'guardrails' => [],
      'voice' => 'feminina', 'needs_more_info' => false, 'next_question' => '', 'user_asked_to_close' => true,
      'canal_pedido' => 'nenhum', 'opcoes_de_resposta' => respostas[:opcoes]
    }
  end

  before do
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(fake_client)
    allow(fake_client).to receive(:create) do |**kwargs|
      lean = kwargs[:input].last[:content].first[:text] == described_class::LEAN_TURN_NOTE
      { text: (lean ? lean_payload : full_payload).to_json, usage: { 'output_tokens' => 100 }, tools_used: [] }
    end
    thread.persist_start_options!(type: 'support', with_knowledge: false)
    thread.append_message!('user', 'Sou corretora de seguros.')
    thread.save!
  end

  def run_turn(fala = nil)
    if fala
      thread.append_message!('user', fala)
      thread.save!
    end
    builder = described_class.new(account: account, build_thread: thread)
    allow(builder).to receive(:credential).and_return({ api_key: 'chave-de-teste' })
    with_modified_env(AI_WEB_SEARCH_ENABLED: 'false') { builder.run!(thread.begin_build!) }
    thread.reload
  end

  it 'asks the model for the ready answers in every creation call, with the creation description' do
    schema = described_class::BUILDER_SCHEMA[:schema]

    expect(schema[:required]).to include('opcoes_de_resposta')
    expect(schema[:properties][:opcoes_de_resposta]).to include(type: 'array', maxItems: 4,
                                                                description: described_class::OpcoesDeResposta::DESCRIPTION_DA_CRIACAO)
    expect(described_class::LEAN_TURN_NOTE).to include('opcoes_de_resposta')
    # O ajuste do piloto continua com a descrição dele, e a chave não se repete na lista de obrigatórias.
    ajuste = described_class::AjustePorLista::SCHEMA[:schema]
    expect(ajuste[:properties][:opcoes_de_resposta][:description]).to eq(described_class::OpcoesDeResposta::DESCRIPTION)
    expect(ajuste[:required].count('opcoes_de_resposta')).to eq(1)
  end

  it 'keeps the answers of the question in the state, without the one too long, in an account without the pilot' do
    expect(Autonomia::Agents::Fase2.ligada?(account)).to be(false)
    expect(run_turn.state['opcoes_de_resposta']).to eq(['Auto e residencial', 'Vida e saúde'])
  end

  it 'keeps none when the model sends fewer than two usable answers' do
    respostas[:opcoes] = [longa, 'Só uma']
    expect(run_turn.state['opcoes_de_resposta']).to eq([])
  end

  it 'clears the answers when the turn closes the agent' do
    run_turn
    respostas[:fechar] = true
    expect(run_turn('Pode fechar.').state['opcoes_de_resposta']).to be_blank
  end
end
