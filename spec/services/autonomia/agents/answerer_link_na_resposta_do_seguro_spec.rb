require 'rails_helper'

# #4184: "e se machucou alguém" voltava com o SAMU certo e um endereço do governo que o cliente não pediu.
RSpec.describe Autonomia::Agents::Answerer, :aggregate_failures do
  let(:slug) { Autonomia::Agents::Tools::Native::SegurosDoCliente::SLUG }
  let(:account) { com_a_carteira!(conta_da_fase2).tap { |conta| conta.enable_features!(Autonomia::Agents::Tools::Native::SegurosDoCliente::FLAG) } }
  let(:agente) { ligar_o_seguro_no!(criar_principal(account)) }
  let(:resposta) do
    { reply: 'Ligue agora para o SAMU no 192. ([gov.br](https://www.gov.br/samu-192/?utm_source=openai))', confidence: 1,
      should_handoff: false, handoff_reason: nil, used_snippet_ids: [], answered_from_knowledge: true }.to_json
  end

  # A IA dublada: chama a ferramenta, quando pedida, e responde com a citação da busca.
  def responder(chamada: nil)
    allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(instance_double(Crm::Ai::CredentialResolver, resolve: 'credencial'))
    cliente = instance_double(Crm::Ai::ResponsesClient)
    saidas = nil
    allow(cliente).to receive(:create_with_tool_executor) do |**_pedido, &executor|
      saidas = executor.call([chamada]) if chamada
      { text: resposta }
    end
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
    [described_class.new(agent: agente, query: 'e se machucou alguém', trust_instruction: true).answer.reply, saidas]
  end

  it 'consultou o seguro: a citação da busca sai, sem deixar pontuação solta' do
    texto, saidas = responder(chamada: { 'name' => slug, 'call_id' => 'c1', 'arguments' => '{}' })

    expect(saidas.first[:output]).to include('"situacao":"seguros"')
    expect(texto).to eq('Ligue agora para o SAMU no 192.')
  end

  it 'não consultou o seguro: o endereço fica, como em toda resposta' do
    expect(responder.first).to eq('Ligue agora para o SAMU no 192. https://www.gov.br/samu-192/')
  end
end
