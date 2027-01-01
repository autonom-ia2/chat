require 'rails_helper'

# #4082 — o botão da tela e o link do artigo vêm na própria resposta, com a conferência de sempre e sem ida a mais.
RSpec.describe Autonomia::Guide::BotoesDaResposta do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:operador) { Autonomia::Guide::Contexto.new(account: conta, user: admin) }
  let(:agente) do
    Autonomia::Agents::Agent.create!(account: conta, name: 'Guia', agent_type: 'custom', status: :active, enabled: false,
                                     instruction: 'Guia.', config: { 'with_knowledge' => false })
  end

  def montar(telas: [], artigos: [], anotacoes: nil, reply: 'É por aqui.', quem: operador)
    described_class.new({ 'reply' => reply, 'telas' => telas, 'artigos' => artigos, 'anotacoes' => anotacoes },
                        agente: agente, operador: quem).montar
  end

  def tela(nome, parametros = nil)
    { 'tela' => nome, 'parametros_json' => parametros&.to_json, 'destaque' => nil, 'rotulo' => 'Tela' }
  end

  def artigo_da_central(id, titulo)
    portal = create(:portal, slug: 'plataforma', account: conta)
    create(:article, account: conta, portal: portal, slug: "plataforma-#{id.tr('.', '-')}", title: titulo, content: 'Passo 1.',
                     status: :published, meta: { 'central' => { 'id' => id } })
  end

  describe 'o formato da resposta' do
    let(:schema) { described_class.schema[:schema] }

    it 'é o de sempre, com a fala em primeiro e os botões no fim', :aggregate_failures do
      expect(schema[:properties].keys.first).to eq(:reply)
      expect(schema[:properties].keys.last(3)).to eq(%i[telas artigos anotacoes])
      expect(schema[:required]).to eq(Autonomia::Agents::PromptBuilder::ANSWER_SCHEMA[:schema][:required] + %w[telas artigos anotacoes])
    end

    # O modo estrito da OpenAI recusa o pedido inteiro quando falta um campo em `required`.
    it 'cumpre o modo estrito e diz quais são as telas de um registro', :aggregate_failures do
      item = schema.dig(:properties, :telas, :items)

      expect(item[:required]).to match_array(item[:properties].keys)
      expect(item[:additionalProperties]).to be(false)
      expect(schema.dig(:properties, :telas, :description)).to include('settings_inbox_show (inboxId)')
    end
  end

  # O que o `Answerer` faz a cada chamada: a saída fica no contexto do turno.
  def buscar_na_central(termo)
    saida = Autonomia::Agents::Tools::Native::GuiaCentral.new(agent: agente, params: { 'termo' => termo }, operador: operador).call
    operador.registrar_chamada({ 'name' => 'ler_da_central', 'arguments' => '{}' }, saida, 1)
  end

  it 'põe os botões na ordem e o link do artigo que a busca já trouxe', :aggregate_failures do
    artigo_da_central('02.04', 'Conectar o WhatsApp')
    buscar_na_central('conectar whatsapp')
    montar(telas: [tela('labels_list'), tela('settings_inbox_new')], artigos: ['02-04'])

    expect(operador.telas.pluck(:route_name)).to eq(%w[labels_list settings_inbox_new])
    expect(operador.artigos).to eq([{ ref: '02-04', titulo: 'Conectar o WhatsApp' }])
  end

  it 'não põe o link de artigo que ele não leu' do
    artigo_da_central('02.04', 'Conectar o WhatsApp')
    montar(artigos: ['02-04', '02.04'])

    expect(operador.artigos).to eq([])
  end

  it 'só leva a UM registro que foi lido', :aggregate_failures do
    montar(telas: [tela('settings_inbox_show', { inboxId: '7' })])
    expect(operador.telas).to eq([])

    operador.lido('[{"id":7,"name":"Sinistros"}]')
    montar(telas: [tela('settings_inbox_show', { inboxId: '7' })])
    expect(operador.telas.first).to include(route_name: 'settings_inbox_show', params: { 'inboxId' => '7' })
  end

  it 'não põe botão que o perfil não abre, nem repete o que a ferramenta já pôs', :aggregate_failures do
    comum = Autonomia::Guide::Contexto.new(account: conta, user: create_crm_agent(account: conta).first)
    montar(telas: [tela('settings_inbox_new')], quem: comum)
    expect(comum.telas).to eq([])

    operador.mostrar({ route_name: 'labels_list', params: {}, highlight: nil })
    montar(telas: [tela('labels_list')])
    expect(operador.telas.size).to eq(1)
  end

  describe 'a lista do que o Guia anotou' do
    def anotar!(user = nil, **)
      Autonomia::Guide::Memoria.create!(account: conta, user: user, autor_id: admin.id, **)
    end

    it 'mostra a parte pedida', :aggregate_failures do
      anotar!(chave: 'cidade', fonte: 'cnpj', texto: 'Curitiba, PR')
      montar(anotacoes: 'empresa')
      expect(operador.anotacoes).to eq('empresa')

      montar(anotacoes: 'tudo')
      expect(operador.anotacoes).to eq('tudo')
    end

    it 'sem nada naquela parte, ou com um valor que não existe, não há lista', :aggregate_failures do
      anotar!(chave: 'cidade', fonte: 'cnpj', texto: 'Curitiba, PR')
      anotar!(create_crm_agent(account: conta).first, texto: 'Fala curto')

      [nil, 'pessoa', 'outra'].each do |parte|
        montar(anotacoes: parte)
        expect(operador.anotacoes).to be_nil
      end
    end
  end

  it 'nunca derruba a resposta', :aggregate_failures do
    expect { montar(telas: ['solta', nil, tela('nao_existe')], artigos: [nil, '99-99']) }.not_to raise_error
    allow(operador).to receive(:mostrar).and_raise(StandardError, 'caiu')
    expect { montar(telas: [tela('labels_list')]) }.not_to raise_error
    expect(operador.telas).to eq([])
  end

  it 'sem texto de resposta, não põe botão' do
    montar(telas: [tela('labels_list')], reply: ' ')

    expect(operador.telas).to eq([])
  end

  describe 'no motor de resposta' do
    let(:pedidos) { [] }

    before do
      allow(Crm::Ai::CredentialResolver).to receive(:new)
        .and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'chave-de-teste' }))
      cliente = instance_double(Crm::Ai::ResponsesClient)
      allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
      allow(cliente).to receive(:create_with_tool_executor) do |**pedido|
        pedidos << pedido
        { text: { reply: 'Nas Etiquetas.', confidence: 0.9, should_handoff: false, handoff_reason: nil, used_snippet_ids: [],
                  answered_from_knowledge: true, telas: [tela('labels_list')], artigos: [] }.to_json }
      end
    end

    def responder(**) = Autonomia::Agents::Answerer.new(agent: agente, query: 'onde ficam as etiquetas?', **).answer

    it 'o Guia pede os botões e os recebe numa ida só', :aggregate_failures do
      expect(responder(operador: operador).reply).to eq('Nas Etiquetas.')
      expect(pedidos.size).to eq(1)
      expect(pedidos.first[:schema]).to eq(described_class.schema)
      expect(operador.telas.pluck(:route_name)).to eq(['labels_list'])
    end

    it 'o agente de atendimento continua com o formato de antes' do
      responder

      expect(pedidos.first[:schema]).to eq(Autonomia::Agents::PromptBuilder::ANSWER_SCHEMA)
    end
  end
end
