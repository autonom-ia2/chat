require 'rails_helper'

# #4010: a Venda::Resposta é subclasse do Answerer e usa partes privadas dele. Uma mudança lá não dá conflito aqui: este spec falha
# quando uma dessas partes some, muda de forma ou ganha o nome de um método nosso.
RSpec.describe Crm::MetaAds::ComentariosIa::Venda::Resposta do
  include_context 'with a venda na conversa'

  let(:pai) { Autonomia::Agents::Answerer }
  let(:atendente) { na_porta(agente('Ana', config: { 'with_knowledge' => false })) }
  let(:cliente) { instance_double(Crm::Ai::ResponsesClient) }
  let(:fala) do
    { reply: 'Oi!', confidence: 0.9, should_handoff: false, handoff_reason: nil, used_snippet_ids: [], answered_from_knowledge: false, venda: {} }
  end

  before do
    create(:crm_meta_ads_comment_care, account: account, inbox: inbox, sells_text: 'Curso', selling_since: 1.day.ago)
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
    allow(cliente).to receive(:create_with_tool_executor).and_return({ text: fala.to_json })
  end

  def motor(**turno)
    conversation = create(:conversation, account: account, inbox: inbox, assignee: nil)
    atendente
    venda = Crm::MetaAds::ComentariosIa::Venda::Contexto.do_turno(conversation, agent: atendente)
    described_class.new(venda: venda, agent: atendente, query: 'Oi', retrieval_query: 'Oi', trust_instruction: true,
                        contexto_do_turno: "Horário: 9h às 18h\n#{venda.texto}", **turno)
  end

  def do_pai(resposta, nome) = resposta.instance_variable_get(nome)

  # Um a mais: o Answerer ganhou um método com o nome de um nosso. Um a menos: o que trocamos saiu de lá, e ninguém mais o chama.
  it 'troca só estes métodos do Answerer' do
    nossos = described_class.instance_methods(false) + described_class.private_instance_methods(false)
    trocados = nossos.select { |nome| pai.method_defined?(nome) || pai.private_method_defined?(nome) }

    expect(trocados).to contain_exactly(:initialize, :generate, :montar_prompt, :schema_da_resposta, :trust_instruction_result, :executar_chamada)
  end

  it 'com os mesmos argumentos', :aggregate_failures do
    formas = { generate: %i[snippets], montar_prompt: %i[snippets], schema_da_resposta: [], trust_instruction_result: %i[parsed snippets],
               executar_chamada: %i[call repetidas tools_by_slug specialists_by_function] }

    formas.each { |nome, argumentos| expect(pai.instance_method(nome).parameters).to eq(argumentos.map { |um| [:req, um] }), nome.to_s }
  end

  it 'o schema de sempre: a fala em `reply` e todos os campos obrigatórios, que é como o nosso é montado', :aggregate_failures do
    schema = Autonomia::Agents::PromptBuilder::ANSWER_SCHEMA[:schema]

    expect(schema.keys).to contain_exactly(:type, :properties, :required, :additionalProperties)
    expect(schema[:properties][:reply]).to eq({ type: 'string' })
    expect(schema[:required]).to match_array(schema[:properties].keys.map(&:to_s))
  end

  it 'o que o turno trouxe fica onde a conferência lê', :aggregate_failures do
    memoria = Autonomia::Agents::PromptParts::Memoria::Blocos.new(antes: 'a', sistema: 's', fatos: 'f', ids: [])
    delivery = Autonomia::Agents::Tools::Delivery.new(conversation: create(:conversation, account: account), agent_inbox: nil)
    historico = [{ role: 'user', content: 'Oi' }]
    resposta = motor(memoria: memoria, delivery: delivery, history: historico, documents: [{ text: 'PDF' }])

    expect(do_pai(resposta, :@agent)).to eq(atendente)
    expect(do_pai(resposta, :@query)).to eq('Oi')
    expect(do_pai(resposta, :@history)).to eq(historico)
    expect(do_pai(resposta, :@documents)).to eq([{ text: 'PDF' }])
    expect(do_pai(resposta, :@memoria)).to have_attributes(antes: 'a', sistema: 's', fatos: 'f')
    expect(do_pai(resposta, :@delivery)).to have_attributes(conversation: be_present, lidas_no_turno: [])
    expect(do_pai(resposta, :@contexto_do_turno)).to start_with("Horário: 9h às 18h\n").and end_with(do_pai(resposta, :@venda).texto)
  end

  it 'depois da resposta, o pedido e o cliente ficam guardados para a segunda ida', :aggregate_failures do
    resposta = motor
    resposta.answer

    expect(do_pai(resposta, :@cliente)).to eq(cliente)
    expect(do_pai(resposta, :@prompt)).to have_attributes(instructions: be_a(String), input: be_an(Array))
  end

  it 'opções, botão e localização ficam de fora, mesmo com a conta tendo os dois', :aggregate_failures do
    allow(Autonomia::Agents::Interacao).to receive(:disponivel?).and_return(true)
    allow(Autonomia::Agents::Interacao::PedidoDeLocalizacao).to receive(:no_turno?).and_return(true)
    allow(Autonomia::Agents::PromptBuilder).to receive(:new).and_call_original
    delivery = Autonomia::Agents::Tools::Delivery.new(conversation: create(:conversation, account: account), agent_inbox: nil)
    motor(delivery: delivery).answer

    expect(Autonomia::Agents::PromptBuilder).to have_received(:new).with(hash_including(interacao: false, localizacao: false))
    expect(cliente).to have_received(:create_with_tool_executor) do |schema:, **|
      expect(schema[:schema][:properties].keys).to include(:reply, :venda)
      expect(schema[:schema][:properties].keys).not_to include(:interacao)
    end
  end
end
