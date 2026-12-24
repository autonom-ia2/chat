require 'rails_helper'

# #4082 — o CRM mostra a conversa pelo número do banco, e a rota dela pede o da tela. O Guia vê um número só, o da tela.
RSpec.describe Autonomia::Guide::NumeroDaConversa do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:operador) { Autonomia::Guide::Contexto.new(account: conta, user: admin) }
  let(:caixa) { create_crm_inbox(account: conta, name: 'Comercial', members: [admin]) }
  let(:conversa) { conversa_de('Juliana') }
  let(:agente) do
    Autonomia::Agents::Agent.create!(account: conta, name: 'Guia', agent_type: 'custom', status: :active, enabled: false,
                                     instruction: 'Guia.', config: { 'with_knowledge' => false })
  end

  around { |exemplo| with_modified_env(CRM_KANBAN_ENABLED: 'true') { exemplo.run } }

  # O número da tela fica longe do número do banco: o que se mede é a troca entre os dois.
  def conversa_de(nome, numero: nil)
    contato = conta.contacts.create!(name: nome)
    create_crm_conversation(account: conta, inbox: caixa, contact: contato).tap do |nova|
      nova.update_columns(display_id: numero || (nova.id + 50_000)) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  def ler_cards(campos: nil)
    funil, etapa = create_crm_pipeline(account: conta, user: admin)
    conta.crm_cards.create!(pipeline: funil, stage: etapa, title: 'Prado', currency: 'BRL', contact: conversa.contact,
                            primary_conversation: conversa, inbox: caixa)
    usar('GuiaLeitura', 'recurso' => 'crm/cards', 'campos' => campos)
  end

  def caminho_de(recurso) = Autonomia::Guide::Rotas.caminho(conta.id, [recurso])

  def usar(ferramenta, params)
    "Autonomia::Agents::Tools::Native::#{ferramenta}".constantize.new(agent: agente, operador: operador, params: params).call
  end

  def passar_a_conversa(numero)
    usar('GuiaExecucao', 'acao' => 'POST conversations/:conversation_id/assignments', 'descricao' => 'Passei a conversa.',
                         'caminho_json' => { conversation_id: numero }.to_json, 'corpo_json' => { assignee_id: admin.id }.to_json)
  end

  it 'o card chega com o número da tela, e passar a conversa dá certo', :aggregate_failures do
    expect(ler_cards).to include("\"conversation_id\":#{conversa.display_id}")

    expect(passar_a_conversa(conversa.display_id)).to start_with('Feito.')
    expect(conversa.reload.assignee).to eq(admin)
  end

  it 'e também com os campos escolhidos', :aggregate_failures do
    expect(ler_cards(campos: %w[conversation.id])).to include("\"conversation.id\":#{conversa.display_id}")

    expect(passar_a_conversa(conversa.display_id)).to start_with('Feito.')
  end

  it 'resolve a conversa que veio no card, uma ou várias', :aggregate_failures do
    ler_cards
    em_lote = { type: 'Conversation', ids: [conversa.display_id] }

    expect(operador.nao_lidos({ id: conversa.display_id }, {}, rota: 'POST conversations/:id/toggle_status')).to eq({})
    expect(operador.nao_lidos({}, em_lote, rota: 'POST bulk_actions')).to eq({})
    expect(operador.nao_lidos({ id: conversa.display_id }, {}, rota: 'PATCH crm/cards/:id').keys).to eq([:id])
  end

  it 'o CRM recebe o número do banco: o retorno nasce na conversa certa', :aggregate_failures do
    ler_cards
    corpo = { follow_up: { title: 'Ligar para o cliente', conversation_id: conversa.display_id, due_at: 1.day.from_now.iso8601 } }

    enviado = described_class.new(conta).no_pedido(caminho_de('crm/follow_ups'), corpo)

    expect(enviado).to eq(follow_up: corpo[:follow_up].merge(conversation_id: conversa.id))
  end

  it 'número que nenhuma leitura trouxe continua recusado', :aggregate_failures do
    expect(passar_a_conversa(conversa.display_id)).to include('não veio de nenhuma')
    expect(conversa.reload.assignee).to be_nil
  end

  it 'com duas conversas lidas, usa a do card', :aggregate_failures do
    outra = conversa_de('Marina', numero: conversa.id)
    usar('GuiaLeitura', 'recurso' => 'conversations', 'campos' => %w[id status])
    lido = ler_cards

    expect(lido).to include("\"conversation_id\":#{conversa.display_id},")
    expect(passar_a_conversa(conversa.display_id)).to start_with('Feito.')
    expect([conversa.reload.assignee, outra.reload.assignee]).to eq([admin, nil])
  end

  describe 'a troca' do
    let(:numero) { described_class.new(conta) }

    def na_leitura(recurso, dados) = JSON.parse(numero.na_leitura(caminho_de(recurso), dados.to_json))

    it 'fora do CRM, `conversation_id` já é o da tela e fica como está' do
      de_onde = ['conversations/7/messages', 'autonomia/agents/3/analytics/conversations', 'autonomia/agents/3/tools']

      expect(de_onde.map { |recurso| na_leitura(recurso, { conversation_id: conversa.id }) }.uniq).to eq(['conversation_id' => conversa.id])
    end

    it 'a conversa dentro de outro registro fica com o número da tela, em qualquer rota' do
      dentro = { conversation: { id: conversa.id, display_id: conversa.display_id } }

      expect(na_leitura('calls', dentro).dig('conversation', 'id')).to eq(conversa.display_id)
    end

    it 'vale para todo registro que traz o número do banco, dentro e fora do CRM' do
      de_onde = ['autonomia/agents/3/faq_suggestions/5/approve', 'autonomia/agents/message_reports', 'crm/ai_suggestions/5/accept',
                 'crm/meta_ads_connection/panel_list', 'conversations/7/reporting_events', 'whatsapp_calls/5']

      expect(de_onde.map { |recurso| na_leitura(recurso, { conversation_id: conversa.id })['conversation_id'] }.uniq).to eq([conversa.display_id])
    end

    it 'conversa apagada fica sem número', :aggregate_failures do
      expect(na_leitura('crm/cards', { id: 7, conversation_id: 999_999 })).to eq('id' => 7, 'conversation_id' => nil)
      expect(numero.no_pedido(caminho_de('crm/cards/9/link_conversation'), { conversation_id: conversa.id })).to eq(conversation_id: 0)
      expect(numero.no_pedido(caminho_de('crm/cards/9'), { conversation_id: '' })).to eq(conversation_id: '')
    end

    it 'o que não é JSON, ou não tem conversa, fica como veio', :aggregate_failures do
      expect(numero.na_leitura(caminho_de('crm/cards'), 'nome;telefone')).to eq('nome;telefone')
      expect(numero.no_pedido(caminho_de('crm/cards/9'), nil)).to be_nil
    end
  end
end
