require 'rails_helper'

# #4010: a resposta do turno, conferida antes de sair.
RSpec.describe Crm::MetaAds::ComentariosIa::Venda::Resposta do
  include_context 'with a venda na conversa'

  let!(:care) do
    create(:crm_meta_ads_comment_care, account: account, inbox: inbox, sells_text: 'Curso por R$ 97', selling_since: 1.day.ago,
                                       sells_excerpts: [{ 'kind' => 'price', 'text' => 'R$ 97' }])
  end
  let!(:atendente) { na_porta(agente('Ana', config: { 'with_knowledge' => false })) }
  let(:conversation) { do_post(care).tap { |conversa| conversa.update!(assignee: nil) } }
  let(:cliente) { instance_double(Crm::Ai::ResponsesClient) }
  let(:pedidos) { [] }

  before do
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
    allow(Rails.logger).to receive(:warn)
  end

  def modelo(resposta, reescrita: nil)
    base = { confidence: 0.9, should_handoff: false, handoff_reason: nil, used_snippet_ids: [], answered_from_knowledge: false }
    allow(cliente).to receive(:create_with_tool_executor) do |**pedido|
      pedidos << pedido
      { text: base.merge(resposta).to_json }
    end
    allow(cliente).to receive(:create).and_return({ text: reescrita.to_json })
  end

  def motor(conversa = conversation)
    venda = Crm::MetaAds::ComentariosIa::Venda::Contexto.do_turno(conversa.reload, agent: atendente)
    described_class.new(venda: venda, agent: atendente, query: 'Quanto custa?', trust_instruction: true, contexto_do_turno: venda.texto)
  end

  it 'a marca vira o preço da dona, e o que ela disse vem à parte', :aggregate_failures do
    modelo({ reply: "Sai por [#{care.id}.preco.1].", venda: { quer_comprar: true, ofereci: false } })
    resposta = motor

    expect(resposta.answer.reply).to eq('Sai por R$ 97.')
    expect(resposta.dados).to include(quer_comprar: true, produto: care.id)
    expect(pedidos.sole[:schema][:name]).to eq('autonomia_agent_answer_venda')
    expect(cliente).not_to have_received(:create)
  end

  it 'a chave da conta saiu com o turno andando: não vai ao modelo com a da plataforma', :aggregate_failures do
    create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'chave-da-plataforma')
    modelo({ reply: 'Oi!', venda: {} })
    resposta = motor
    account.hooks.where(app_id: 'crm_kanban_ai').destroy_all

    expect(resposta.answer.reply).to be_blank
    expect(cliente).not_to have_received(:create_with_tool_executor)
  end

  it 'preço inventado: sai a primeira das duas versões que passar' do
    modelo({ reply: 'Sai por R$ 50.', venda: {} }, reescrita: { com_valores: 'Sai por R$ 51.', sem_valores: 'Vou confirmar o valor.' })

    expect(motor.answer.reply).to eq('Vou confirmar o valor.')
  end

  it 'nenhuma versão passou: nada sai, e o log conta só com ids', :aggregate_failures do
    modelo({ reply: 'Sai por R$ 50.', venda: {} }, reescrita: { com_valores: 'Sai por R$ 51.', sem_valores: 'Custa R$ 52.' })
    resposta = motor

    expect(resposta.answer.reply).to be_blank
    expect(resposta.sem_resposta?).to be(true)
    expect(Rails.logger).to have_received(:warn).with(
      "[comentarios_ia] venda_sem_resposta motivo=sem_fonte account=#{account.id} agent=#{atendente.id} " \
      "conversation=#{conversation.id} cares=#{care.id}"
    )
  end

  it 'a segunda ida falhou: conta como sem resposta' do
    modelo({ reply: 'Sai por R$ 50.', venda: {} })
    allow(cliente).to receive(:create).and_raise(Crm::Ai::ResponsesClient::Error)
    resposta = motor
    resposta.answer

    expect(resposta.sem_resposta?).to be(true)
  end

  describe 'o agente que já era da conta e tem agenda' do
    let(:nativa) { Autonomia::Agents::Tools::Native::InsuranceCapabilities }

    before do
      atendente.update!(config: atendente.config.merge('native_tool_slugs' => [nativa.slug]))
      allow(nativa).to receive(:available_for?).and_return(true)
      allow(nativa).to receive(:new).and_return(instance_double(nativa, call: { livres: ['2026-12-24T15:00:00-03:00'] }.to_json))
    end

    def com_agenda(fala, reescrita: {})
      modelo({}, reescrita: reescrita)
      allow(cliente).to receive(:create_with_tool_executor) do |**_pedido, &executor|
        executor.call([{ 'name' => 'consultar_produtos_cotacao', 'call_id' => 'c1', 'arguments' => '{}' }])
        { text: { reply: fala, confidence: 0.9, should_handoff: false, handoff_reason: nil, used_snippet_ids: [],
                  answered_from_knowledge: false, venda: {} }.to_json }
      end
    end

    it 'diz o horário que a agenda devolveu, sem segunda ida', :aggregate_failures do
      com_agenda('Tenho 15h amanhã.')

      expect(motor.answer.reply).to eq('Tenho 15h amanhã.')
      expect(cliente).not_to have_received(:create)
    end

    # Nem o relógio nem o calendário autorizam hora: às 16:00 em ponto, e do dia 2 ao dia 16, "16h" saía.
    [[2026, 12, 24, 16, 0], [2026, 12, 24, 16, 2], [2027, 1, 5, 9, 30]].each do |quando|
      it "horário que a agenda não devolveu não sai (#{quando.join('-')})" do
        travel_to(ActiveSupport::TimeZone['America/Sao_Paulo'].local(*quando))
        com_agenda('Tenho 16h amanhã.', reescrita: { com_valores: 'Tenho 15h amanhã.', sem_valores: 'Tenho horário.' })

        expect(motor.answer.reply).to eq('Tenho 15h amanhã.')
      end
    end

    it 'o dia de amanhã sai, sem segunda ida', :aggregate_failures do
      travel_to(ActiveSupport::TimeZone['America/Sao_Paulo'].local(2027, 1, 5, 9, 30))
      com_agenda('Amanhã, dia 6, tenho 15h.')

      expect(motor.answer.reply).to eq('Amanhã, dia 6, tenho 15h.')
      expect(cliente).not_to have_received(:create)
    end
  end

  it 'o histórico consultado não autoriza preço de outro dia' do
    allow(cliente).to receive(:create).and_return({ text: { com_valores: 'Hoje é R$ 50.', sem_valores: 'O valor mudou.' }.to_json })
    allow(cliente).to receive(:create_with_tool_executor) do |**_pedido, &executor|
      executor.call([{ 'name' => 'consultar_historico', 'call_id' => 'c1', 'arguments' => '{}' }])
      { text: { reply: 'Continua R$ 50.', confidence: 0.9, should_handoff: false, handoff_reason: nil, used_snippet_ids: [],
                answered_from_knowledge: false, venda: {} }.to_json }
    end
    resposta = motor
    allow(resposta).to receive(:dispatch_tool_call).and_return({ trechos: ['Você: o curso sai por R$ 50'] }.to_json)

    expect(resposta.answer.reply).to eq('O valor mudou.')
  end

  describe 'com vários produtos' do
    let!(:mentoria) do
      create(:crm_meta_ads_comment_care, account: account, inbox: inbox, sells_text: 'Mentoria por R$ 497', selling_since: 1.hour.ago,
                                         sells_excerpts: [{ 'kind' => 'price', 'text' => 'R$ 497' }])
    end
    let(:direto) { create(:conversation, account: account, inbox: inbox, assignee: nil) }

    it 'cada parte com o seu preço; sem produto certo, não escolhe por ela', :aggregate_failures do
      modelo({ partes: [{ produto: care.id, texto: "Curso: [#{care.id}.preco.1]" },
                        { produto: mentoria.id, texto: "Mentoria: [#{mentoria.id}.preco.1]" }],
               venda: { quer_comprar: true, produto: nil } })
      resposta = motor(direto)

      expect(resposta.answer.reply).to eq("Curso: R$ 97\n\nMentoria: R$ 497")
      expect(resposta.dados).to include(produto: nil, falado: nil)
    end
  end
end
