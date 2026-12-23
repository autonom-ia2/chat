require 'rails_helper'

# Sem crédito ou com a chave recusada, o Guia diz o motivo e onde resolver (#4082, termo 1.6).
RSpec.describe Autonomia::Guide::MotivoDaIa do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:agente_humano) { create(:user, account: conta, role: :agent) }
  let(:guia) do
    Autonomia::Agents::Agent.create!(account: conta, name: 'Guia da Plataforma', agent_type: 'custom', status: :active, enabled: false,
                                     instruction: 'Guia.', config: { 'system_key' => Autonomia::Guide::Seed::SYSTEM_KEY })
  end
  let(:origem) { :hook }
  let(:cliente) { instance_double(Crm::Ai::ResponsesClient) }

  before do
    allow(Crm::Ai::CredentialResolver).to receive(:new)
      .and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'x', api_base: 'https://api.openai.com', source: origem }))
    allow(Autonomia::Guide::Seed).to receive(:ready_agent_for).and_return(guia)
    allow(Autonomia::Agents::Retriever).to receive(:new).and_return(instance_double(Autonomia::Agents::Retriever, retrieve: []))
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
  end

  def ia_falha(**)
    allow(cliente).to receive(:create_with_tool_executor).and_raise(Crm::Ai::ResponsesClient::Error.new('falhou', **))
  end

  def perguntar(user = admin, registro: nil)
    Autonomia::Guide::Chat.new(account: conta, user: user, message: 'oi', registro: registro).perform
  end

  it 'sem crédito: quem cuida da conta recebe o link para colocar', :aggregate_failures do
    ia_falha(status: 429, code: 'insufficient_quota')

    resposta = perguntar

    expect(resposta).to have_attributes(available: true, retido: nil, navigations: [])
    expect(resposta.text).to include('credit', described_class::LINK_DO_CREDITO)
  end

  it 'chave recusada: leva à tela da IA da conta' do
    ia_falha(status: 401, code: 'invalid_api_key')

    expect(perguntar.navigation).to include(route_name: 'settings_applications_integration',
                                            params: { 'integration_id' => 'crm_kanban_ai' })
  end

  it 'quem não pode mexer na chave é mandado a quem pode, sem botão que não abre', :aggregate_failures do
    ia_falha(status: 401)

    resposta = perguntar(agente_humano)

    expect(resposta.text).to include('administrator')
    expect(resposta.navigations).to eq([])
  end

  it 'o motivo fica no diagnóstico do turno' do
    ia_falha(status: 401)
    registro = Autonomia::Guide::Registro.new
    perguntar(registro: registro)

    expect(registro.diagnostico).to include('sem_resposta' => described_class::CHAVE_INVALIDA, 'retido' => false)
  end

  it 'falha passageira segue pedindo para perguntar de novo' do
    ia_falha(status: 503)

    expect(perguntar.retido).to be(true)
  end

  describe 'a chave da instalação' do
    let(:origem) { :system }

    it 'não manda a pessoa resolver o que não é dela' do
      ia_falha(status: 429, code: 'insufficient_quota')

      expect(perguntar).to have_attributes(text: nil, retido: true)
    end
  end

  # Nos agentes de atendimento, quem lê é o cliente: o código do erro continua o de sempre.
  it 'fora do Guia, a falha da IA não muda' do
    ia_falha(status: 429, code: 'insufficient_quota')

    expect(Autonomia::Agents::Answerer.new(agent: guia, query: 'oi').answer.error).to eq('ai_unavailable')
  end

  describe 'a primeira pergunta de uma conta sem manual' do
    before { allow(Autonomia::Guide::Seed).to receive(:ready_agent_for).and_return(nil) }

    it 'prepara o manual e responde na mesma pergunta' do
      allow(Autonomia::Guide::Seed).to receive(:preparar!).and_return(guia)
      allow(cliente).to receive(:create_with_tool_executor)
        .and_return({ text: { reply: 'Oi! Como ajudo?', confidence: 1.0, answered_from_knowledge: true, used_snippet_ids: [] }.to_json })

      expect(perguntar.text).to eq('Oi! Como ajudo?')
    end

    it 'sem crédito para preparar, diz o motivo' do
      allow(Autonomia::Guide::Seed).to receive(:preparar!)
        .and_raise(Autonomia::Agents::EmbeddingService::EmbeddingError, Autonomia::Agents::EmbeddingService::SEM_CREDITO)

      expect(perguntar.text).to include(described_class::LINK_DO_CREDITO)
    end

    it 'não deu agora: continua tentando na fila e diz que está se preparando', :aggregate_failures do
      allow(Autonomia::Guide::Seed).to receive(:preparar!).and_raise(Autonomia::Agents::EmbeddingService::Passageira, 'prazo')
      allow(Autonomia::Guide::Seed).to receive(:ensure_async_for).and_return(true)

      expect(perguntar.text).to eq(I18n.t('autonomia.guide.preparando'))
      expect(Autonomia::Guide::Seed).to have_received(:ensure_async_for).with(conta)
    end
  end
end
