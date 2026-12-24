require 'rails_helper'

# #593 — o portão de confiança retinha a resposta certa do Guia. "Não encontrei
# o contato Pedro", dito DEPOIS de ler os contatos da conta, caía no piso do
# "não achei" (0.29) e a pessoa recebia "resposta retida". O que ancora a
# resposta do Guia é a leitura da conta, e o portão passou a saber disso.
#
# O piso continua valendo onde ele protege: agente de atendimento (sem
# `operador`) que diz "não achei a informação do frete" vai para um humano. No Guia o
# portão não retém resposta (#914).
RSpec.describe Autonomia::Agents::Answerer do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:agente) do
    Autonomia::Agents::Agent.create!(account: conta, name: 'Guia', agent_type: 'custom', status: :active,
                                     enabled: true, instruction: 'Guia.', config: { 'with_knowledge' => false })
  end
  let(:nao_encontrei) do
    { reply: 'Não encontrei nenhum contato chamado Pedro nesta conta.', confidence: 0.95, should_handoff: false,
      handoff_reason: nil, used_snippet_ids: [], answered_from_knowledge: true }.to_json
  end

  before do
    allow(Crm::Ai::CredentialResolver).to receive(:new)
      .and_return(instance_double(Crm::Ai::CredentialResolver, resolve: 'ai-credential'))
    allow(Crm::Ai::ResponsesClient).to receive(:new)
      .and_return(instance_double(Crm::Ai::ResponsesClient, create_with_tool_executor: { text: nao_encontrei }))
  end

  def responder(operador: nil)
    described_class.new(agent: agente, query: 'abre a ficha do Pedro', operador: operador).answer
  end

  it 'mantém o piso do "não achei" para o agente de atendimento' do
    expect(responder.handoff[:should]).to be(true)
  end

  it 'deixa passar o "não encontrei" do Guia que leu a conta', :aggregate_failures do
    guia = Autonomia::Guide::Contexto.new(account: conta, user: admin)
    guia.lido('[] [NOTA INTERNA, não repita: são 0 no total, com os filtros desta leitura.]')

    resultado = responder(operador: guia)

    expect(resultado.handoff[:should]).to be(false)
    expect(resultado.reply).to include('Não encontrei')
  end

  # #914 — o portão não troca mais a resposta do Guia por "encaminhe ao suporte". Quem garante
  # que ele lê antes de afirmar é a instrução ("Leia antes de responder") e a bateria de cenários,
  # não a retenção — que entregava uma oferta de suporte no lugar de qualquer resposta.
  it 'não retém mais o "não encontrei" do Guia, mesmo sem leitura no turno', :aggregate_failures do
    guia = Autonomia::Guide::Contexto.new(account: conta, user: admin)

    resultado = responder(operador: guia)

    expect(resultado.handoff[:should]).to be(false)
    expect(resultado.reply).to include('Não encontrei')
  end

  # #4083 — o link que a pessoa viu clicável enquanto o Guia escrevia não vira endereço puro no final.
  it 'o link fica clicável na resposta do Guia; no atendimento vai o endereço puro', :aggregate_failures do
    texto = { reply: 'Está no [site da Susep](https://exemplo.com/a?utm_source=openai).', confidence: 0.95, should_handoff: false,
              handoff_reason: nil, used_snippet_ids: [], answered_from_knowledge: true }.to_json
    allow(Crm::Ai::ResponsesClient).to receive(:new)
      .and_return(instance_double(Crm::Ai::ResponsesClient, create_with_tool_executor: { text: texto }))
    guia = Autonomia::Guide::Contexto.new(account: conta, user: admin)

    expect(responder(operador: guia).reply).to eq('Está no [site da Susep](https://exemplo.com/a).')
    expect(responder.raw_reply).to eq('Está no https://exemplo.com/a.')
  end

  # #4083 — a resposta aparece enquanto é escrita só no Guia, e só com um pedido na tela.
  it 'só o Guia recebe a resposta aos poucos; o atendimento pede ao modelo como sempre', :aggregate_failures do
    recebidos = []
    cliente = instance_double(Crm::Ai::ResponsesClient)
    allow(cliente).to receive(:create_with_tool_executor) do |**kwargs|
      recebidos << kwargs
      { text: nao_encontrei }
    end
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
    guia = Autonomia::Guide::Contexto.new(account: conta, user: admin, pedido_id: 'p1')

    responder
    responder(operador: guia)

    expect(recebidos.first).not_to have_key(:ouvinte)
    expect(recebidos.last[:ouvinte]).to be(guia.ao_vivo)
  end
end
