require 'rails_helper'

# #3530 — as ferramentas da agente na ligação: as do dono e as três da voz.
RSpec.describe Autonomia::Agents::Voz::Ferramentas do
  let(:account) { conta_da_fase2 }
  let(:inbox) do
    create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true }).inbox
  end
  # Como nasce: suja (display_id gravado pelo gatilho do banco). O código trava o registro relido e aguenta.
  let(:conversation) { create(:conversation, inbox: inbox, account: account) }
  let(:agent) { criar_principal(account) }
  let(:ferramentas) { described_class.new(agent: agent, conversation: conversation) }

  it 'oferece as três ferramentas da voz' do
    expect(ferramentas.schemas.pluck(:name)).to include('consultar_base', 'chamar_alguem_da_equipe', 'encerrar_ligacao')
  end

  it 'encerrar_ligacao pede para desligar' do
    expect(ferramentas.executar('encerrar_ligacao', '{"combinado":"visita marcada"}', call_id: 'c1')).to eq(['{"ok":true}', :encerrar])
  end

  it 'chamar alguém avisa a equipe pela Atribuição' do
    account.enable_features!(Autonomia::Agents::AgenteSoInforma::FLAG)
    allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_comecou!)
    allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_terminou!).with(conversation).and_return('agendada')

    saida, acao = ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"quer falar com o gerente"}', call_id: 'c1')

    expect(acao).to be_nil
    expect(JSON.parse(saida)).to include('ok' => true)
    expect(Autonomia::Agents::AgenteSoInforma).to have_received(:fala_comecou!)
      .with(agent: agent, conversation: conversation, reason: 'human_requested', message: nil)
    expect(Notification.where(notification_type: 'conversation_handoff_request').count).to eq(0)
  end

  it 'o que o cliente pediu vira nota privada na conversa, para quem for atender saber para quê (#3530)' do
    account.enable_features!(Autonomia::Agents::AgenteSoInforma::FLAG)
    robo = create(:agent_bot, account: account)
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: robo)
    allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_comecou!)
    allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_terminou!).with(conversation).and_return('agendada')

    ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"quer mudar a data da visita"}', call_id: 'c1')

    nota = conversation.messages.where(private: true).last
    expect(nota.content).to eq('Na ligação, o cliente pediu para falar com uma pessoa: quer mudar a data da visita')
    expect(nota.content_attributes).to include(Autonomia::Agents::Voz::AvisoAEquipe::MARCA_DA_NOTA => true)
    expect(nota.sender).to eq(robo)
    expect(conversation.messages.where(private: false, message_type: :outgoing)).to be_empty
  end

  it 'sem motivo, não há nota' do
    account.enable_features!(Autonomia::Agents::AgenteSoInforma::FLAG)
    allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_comecou!)
    allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_terminou!).with(conversation).and_return('agendada')

    ferramentas.executar('chamar_alguem_da_equipe', '{}', call_id: 'c1')

    expect(conversation.messages.where(private: true)).to be_empty
  end

  it 'sem conseguir avisar e sem motivo, não diz que ficou registrado' do
    allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar_quem_cuida).and_return(false)

    saida, = ferramentas.executar('chamar_alguem_da_equipe', '{}', call_id: 'c1')

    expect(JSON.parse(saida)).to include('ok' => false)
    expect(JSON.parse(saida)['aviso']).not_to include('registrado')
  end

  it 'sem conseguir avisar, com o motivo anotado, diz que o pedido ficou registrado' do
    allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar_quem_cuida).and_return(false)

    saida, = ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"quer falar com o gerente"}', call_id: 'c1')

    expect(JSON.parse(saida)['aviso']).to include('ficou registrado na conversa')
  end

  it 'sem conseguir avisar e com a nota deste pedido falhando, não diz que ficou registrado (mesmo com outra nota recente)' do
    allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar_quem_cuida).and_return(false)
    ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"pedido anterior"}', call_id: 'c1')
    allow(Messages::MessageBuilder).to receive(:new).and_raise(StandardError)

    saida, = ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"pedido novo"}', call_id: 'c2')

    expect(JSON.parse(saida)['aviso']).not_to include('registrado')
  end

  %w[adiada_pelo_intervalo ja_adiada].each do |desfecho|
    it "a avaliação da Atribuição ficou para o fim do intervalo (#{desfecho}): conta como aviso, sem pedido aos administradores" do
      account.enable_features!(Autonomia::Agents::AgenteSoInforma::FLAG)
      create(:user, account: account, role: :administrator)
      allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_comecou!)
      allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_terminou!).with(conversation).and_return(desfecho)

      saida, = ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"quer falar com o gerente"}', call_id: 'c1')

      expect(JSON.parse(saida)).to include('ok' => true)
      expect(Notification.where(notification_type: 'conversation_handoff_request').count).to eq(0)
    end
  end

  it 'a Atribuição não vai avaliar (sem passagem configurada): os administradores recebem o pedido' do
    account.enable_features!(Autonomia::Agents::AgenteSoInforma::FLAG)
    admin = create(:user, account: account, role: :administrator)
    allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_comecou!)
    allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_terminou!).with(conversation).and_return('sem_passagem')

    saida = nil
    expect do
      saida, = ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"quer falar com o gerente"}', call_id: 'c1')
    end.to change { Notification.where(user: admin, notification_type: 'conversation_handoff_request', primary_actor: conversation).count }.by(1)
    expect(JSON.parse(saida)).to include('ok' => true)
  end

  it 'sem a flag agente_so_informa, chamar alguém passa a conversa para a equipe, como no texto' do
    account.disable_features!('agente_so_informa')
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: create(:agent_bot, account: account))
    allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_comecou!)
    allow(Autonomia::Agents::Operate).to receive(:espelho_no_comando?).and_return(true)
    allow(conversation).to receive(:bot_handoff!)
    allow(Autonomia::Agents::NotaDoEncaminhamento).to receive(:postar)

    saida, = ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"quer falar com o gerente"}', call_id: 'c1')

    expect(JSON.parse(saida)).to include('ok' => true)
    expect(Autonomia::Agents::AgenteSoInforma).not_to have_received(:fala_comecou!)
    expect(conversation).to have_received(:bot_handoff!)
    expect(Autonomia::Agents::NotaDoEncaminhamento).to have_received(:postar).with(conversation)
  end

  it 'sem a flag, a conversa não é desta agente e ninguém está nela: os administradores recebem o pedido' do
    account.disable_features!('agente_so_informa')
    admin = create(:user, account: account, role: :administrator)
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: create(:agent_bot, account: account))

    saida = nil
    expect do
      saida, = ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"quer falar com o gerente"}', call_id: 'c1')
    end.to change { Notification.where(user: admin, notification_type: 'conversation_handoff_request', primary_actor: conversation).count }.by(1)
    expect(JSON.parse(saida)).to include('ok' => true)
    expect(conversation.reload.assignee_agent_bot_id).to be_nil
  end

  it 'sem a flag, uma pessoa já está na conversa: a equipe já está com o cliente, sem pedido aos administradores' do
    account.disable_features!('agente_so_informa')
    create(:user, account: account, role: :administrator)
    atendente = create(:user, account: account, role: :agent)
    create(:inbox_member, inbox: inbox, user: atendente)
    conversation.update!(assignee: atendente)
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: create(:agent_bot, account: account))

    saida, = ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"quer falar com o gerente"}', call_id: 'c1')

    expect(JSON.parse(saida)).to include('ok' => true)
    expect(Notification.where(notification_type: 'conversation_handoff_request').count).to eq(0)
  end

  it 'sem a flag, a conversa já espera uma pessoa: sem pedido aos administradores' do
    account.disable_features!('agente_so_informa')
    create(:user, account: account, role: :administrator)
    conversation.update!(additional_attributes: { Conversation::BOT_HANDOFF_WAITING_SINCE_KEY => Time.current.iso8601 })
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: create(:agent_bot, account: account))

    saida, = ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"quer falar com o gerente"}', call_id: 'c1')

    expect(JSON.parse(saida)).to include('ok' => true)
    expect(Notification.where(notification_type: 'conversation_handoff_request').count).to eq(0)
  end

  it 'o banco falha ao passar a conversa: os administradores recebem o pedido e o erro aparece' do
    account.disable_features!('agente_so_informa')
    admin = create(:user, account: account, role: :administrator)
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: create(:agent_bot, account: account))
    allow(conversation).to receive(:with_lock).and_raise(ActiveRecord::LockWaitTimeout)
    tracker = instance_double(ChatwootExceptionTracker, capture_exception: nil)
    allow(ChatwootExceptionTracker).to receive(:new).and_return(tracker)

    expect do
      ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"quer falar com o gerente"}', call_id: 'c1')
    end.to change { Notification.where(user: admin, notification_type: 'conversation_handoff_request', primary_actor: conversation).count }.by(1)
    expect(tracker).to have_received(:capture_exception)
  end

  it 'ninguém pôde ser avisado (contato bloqueado e banco falhando): a agente não diz que avisou' do
    account.disable_features!('agente_so_informa')
    create(:user, account: account, role: :administrator)
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: create(:agent_bot, account: account))
    conversation.contact.update!(blocked: true)
    allow(conversation).to receive(:with_lock).and_raise(ActiveRecord::LockWaitTimeout)
    allow(ChatwootExceptionTracker).to receive(:new).and_return(instance_double(ChatwootExceptionTracker, capture_exception: nil))

    saida, = ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"quer falar com o gerente"}', call_id: 'c1')

    expect(JSON.parse(saida)).to include('ok' => false)
    expect(Notification.where(notification_type: 'conversation_handoff_request').count).to eq(0)
  end

  it 'consultar a base sem pergunta não busca nada' do
    expect(ferramentas.executar('consultar_base', '{}', call_id: 'c1')).to eq(['{"trechos":[]}', nil])
  end

  it 'ferramenta que o agente não tem é recusada' do
    saida, acao = ferramentas.executar('apagar_tudo', '{}', call_id: 'c1')

    expect(acao).to be_nil
    expect(saida).to eq(Autonomia::Agents::Tools::Recusa.saida('unknown_tool'))
  end

  describe 'mandar por escrito durante a ligação (#3606 C1)' do
    let(:robo) { create(:agent_bot, account: account) }
    let(:call) do
      create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C1',
                    status: 'in_progress', meta: { 'agente_ia' => agent.id })
    end
    let(:ferramentas) { described_class.new(agent: agent, conversation: conversation, call: call) }

    before { Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: robo) }

    def escritas = conversation.messages.reload.where(private: false, message_type: :outgoing)

    it 'oferece a ferramenta à voz' do
      expect(ferramentas.schemas.pluck(:name)).to include('mandar_por_escrito')
    end

    it 'o texto do modelo sai na conversa em nome do robô-espelho, marcado com a ligação, e a saída diz o que foi' do
      saida, acao = ferramentas.executar('mandar_por_escrito', '{"texto":"Rua das Flores, 100. Até amanhã às 10h!"}', call_id: 'f1')

      expect(acao).to be_nil
      expect(JSON.parse(saida)).to include('ok' => true, 'enviado' => 'Rua das Flores, 100. Até amanhã às 10h!')
      expect(escritas.sole).to have_attributes(content: 'Rua das Flores, 100. Até amanhã às 10h!', sender: robo)
      expect(escritas.sole.content_attributes).to include(described_class::MARCA_DO_ENVIO => call.id, 'autonomia_agent_id' => agent.id)
    end

    it 'a mesma chamada ou o mesmo texto na mesma ligação não sai duas vezes (defeito, não uso)' do
      ferramentas.executar('mandar_por_escrito', '{"texto":"Rua das Flores, 100"}', call_id: 'f1')
      repetida, = ferramentas.executar('mandar_por_escrito', '{"texto":"outro texto"}', call_id: 'f1')
      mesmo_texto, = ferramentas.executar('mandar_por_escrito', '{"texto":" rua das flores, 100 "}', call_id: 'f2')
      ferramentas.executar('mandar_por_escrito', '{"texto":"E o horário é às 10h"}', call_id: 'f3')

      expect(JSON.parse(repetida)).to include('ok' => true, 'ja_mandado' => true)
      expect(JSON.parse(mesmo_texto)).to include('ja_mandado' => true)
      expect(escritas.pluck(:content)).to eq(['Rua das Flores, 100', 'E o horário é às 10h'])
    end

    it 'fora da janela de resposta do canal, nada sai e a agente sabe dizer' do
      allow(conversation).to receive(:can_reply_automatically?).and_return(false)

      saida, = ferramentas.executar('mandar_por_escrito', '{"texto":"Rua das Flores, 100"}', call_id: 'f1')

      expect(JSON.parse(saida)).to include('ok' => false)
      expect(escritas).to be_empty
    end

    it 'texto vazio não sai' do
      saida, = ferramentas.executar('mandar_por_escrito', '{"texto":"  "}', call_id: 'f1')

      expect(JSON.parse(saida)).to include('ok' => false)
      expect(escritas).to be_empty
    end

    it 'encerrar guarda o combinado e se ele depende da equipe, para o turno de depois (#3606 C1/E4)' do
      saida, acao = ferramentas.executar('encerrar_ligacao', '{"combinado":"a corretora manda a cotação amanhã","depende_da_equipe":true}',
                                         call_id: 'e1')

      expect([saida, acao]).to eq(['{"ok":true}', :encerrar])
      expect(call.reload.meta).to include(described_class::COMBINADO => 'a corretora manda a cotação amanhã',
                                          described_class::DA_EQUIPE => true)
    end

    it 'encerrar sem combinado não guarda combinado' do
      ferramentas.executar('encerrar_ligacao', '{"combinado":""}', call_id: 'e1')

      expect(call.reload.meta[described_class::COMBINADO]).to be_nil
      expect(call.meta[described_class::DA_EQUIPE]).to be(false)
    end
  end
end
