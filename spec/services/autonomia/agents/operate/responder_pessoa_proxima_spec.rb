require 'rails_helper'

# #4009: com quem é próximo do dono, o agente só responde o que é da empresa. A conversa pessoal vai para quem marcou, com
# uma nota que só a equipe lê.
RSpec.describe Autonomia::Agents::Operate::Responder do
  let(:account) { create(:account, locale: 'pt_BR', internal_attributes: { 'autonomia_agents_enabled' => true }) }
  let(:inbox) { create(:inbox, account: account) }
  let(:marina) { create(:user, account: account, role: :agent, name: 'Marina Lopes', display_name: 'Marina') }
  let(:contact) do
    create(:contact, account: account, name: 'Ana Souza', relacao: :proxima, relacao_marcada_em: 1.day.ago, relacao_marcada_por_id: marina.id)
  end
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact, assignee: nil) }
  let(:agent_bot) { create(:agent_bot, account: account) }
  let(:agent) { criar_principal(account, nome: 'Clara') }
  let(:agent_inbox) { Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: agent_bot) }
  let(:da_empresa) { false }
  let(:assunto) { instance_double(Autonomia::Agents::Operate::AssuntoComPessoaProxima, da_empresa?: da_empresa) }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', AI_HUMANIZE_DELIVERY: 'false', AI_AGENT_MEDIA: 'false') { example.run }
  end

  before do
    account.enable_features!('contato_relacao', 'agente_sabe_quem_fala')
    inbox.add_members([marina.id])
    conversation.update!(ai_assignee: agent_bot)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'Bora no churrasco sábado?')
    allow(Autonomia::Agents::Operate::AssuntoComPessoaProxima).to receive(:new).and_return(assunto)
    lia_responde('A jaqueta está R$ 189.')
  end

  def online(*users)
    allow(OnlineStatusTracker).to receive(:get_available_users).and_return(users.to_h { |user| [user.id.to_s, 'online'] })
  end

  def perform = described_class.new(conversation: conversation, agent_inbox: agent_inbox).perform
  def publicas = conversation.messages.reload.where(private: false, message_type: :outgoing)
  def notas = conversation.messages.reload.where(private: true).pluck(:content)
  def eventos = Autonomia::Agents::AgentEvent.skipped_pessoa_proxima

  it 'conversa pessoal: não responde, passa a quem marcou e deixa a nota', :aggregate_failures do
    online(marina)

    expect(perform).to have_attributes(status: :skipped, error: 'pessoa_proxima')

    expect(Autonomia::Agents::Answerer).not_to have_received(:new)
    expect(publicas).to be_empty
    expect(conversation.reload.assignee).to eq(marina)
    expect(notas).to eq(['Ana é uma pessoa próxima, então não respondi. Marina, agora é com você.'])
    expect(eventos.sole).to have_attributes(conversation_id: conversation.id, handoff_reason: 'pessoa_proxima')
  end

  it 'sem rede para perguntar ao modelo: não responde e passa a quem marcou, com a nota', :aggregate_failures do
    cliente = instance_double(Crm::Ai::ResponsesClient)
    allow(cliente).to receive(:create).and_raise(Errno::EADDRNOTAVAIL)
    allow(Crm::Ai::Config).to receive(:enabled?).and_return(true)
    allow(Autonomia::Agents::Operate::AssuntoComPessoaProxima).to receive(:new).and_call_original
    allow(Autonomia::Agents::Operate::AssuntoComPessoaProxima).to receive(:cliente_da_conta).and_return(cliente)
    online(marina)

    expect(perform).to have_attributes(status: :skipped, error: 'pessoa_proxima')

    expect(cliente).to have_received(:create).once
    expect(publicas).to be_empty
    expect(conversation.reload.assignee).to eq(marina)
    expect(notas).to eq(['Ana é uma pessoa próxima, então não respondi. Marina, agora é com você.'])
  end

  it 'ninguém online: a conversa espera, e a próxima mensagem pessoal segue calada, sem nota repetida', :aggregate_failures do
    online

    2.times { expect(perform.status).to eq(:skipped) }

    expect(conversation.reload).to be_bot_handoff_waiting
    expect(notas).to eq(['Ana é uma pessoa próxima de Marina, então não respondi. Quem puder, responda por aqui.'])
    expect(eventos.count).to eq(1)
    expect(publicas).to be_empty
  end

  it 'quem marcou saiu da conta: vai para quem cuida da caixa', :aggregate_failures do
    colega = create(:user, account: account, role: :agent, name: 'Bruno Dias', display_name: 'Bruno')
    inbox.add_members([colega.id])
    contact.update!(relacao_marcada_por_id: create(:user).id)
    online(colega)

    perform

    expect(conversation.reload.assignee).to eq(colega)
    expect(notas).to eq(['Ana é uma pessoa próxima, então não respondi. Bruno, agora é com você.'])
  end

  it 'nome que começa por emoji: a nota chama a pessoa pelo nome' do
    contact.update!(name: '🌸 Ana Souza')
    online(marina)

    perform

    expect(notas).to eq(['Ana é uma pessoa próxima, então não respondi. Marina, agora é com você.'])
  end

  it 'fora do horário do agente, a conversa pessoal também vai para quem marcou, com a nota', :aggregate_failures do
    allow(Autonomia::Agents::Operate::EngagementGate).to receive(:new)
      .and_return(instance_double(Autonomia::Agents::Operate::EngagementGate, blocked_reason: 'schedule'))
    online(marina)

    perform

    expect(conversation.reload.assignee).to eq(marina)
    expect(notas.size).to eq(1)
    expect(Autonomia::Agents::AgentEvent.skipped_schedule).to be_empty
  end

  it 'a equipe responde enquanto o modelo lê: não passa nem deixa nota', :aggregate_failures do
    Autonomia::Agents::Fase2.ligar!(account)
    pergunta = conversation.messages.incoming.last
    allow(assunto).to receive(:da_empresa?) do
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, sender: marina, content: 'Bora!')
      false
    end

    described_class.new(conversation: conversation, agent_inbox: agent_inbox, reply_to_message_id: pergunta.id).perform

    expect(eventos).to be_empty
    expect(notas).to be_empty
  end

  it 'a pessoa escreve de novo enquanto o modelo lê: não passa, e o turno da mensagem nova decide', :aggregate_failures do
    Autonomia::Agents::Fase2.ligar!(account)
    lida = conversation.messages.incoming.last
    allow(assunto).to receive(:da_empresa?) do
      nova = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'Quanto tá a jaqueta?')
      marca = Autonomia::Agents::Operate::ReplyJob.marca_do_debounce(nova.id, 0)
      conversa = Conversation.find(conversation.id)
      conversa.update!(additional_attributes: conversa.additional_attributes.merge(Autonomia::Agents::Operate::ReplyJob::DEBOUNCE_KEY => marca))
      false
    end

    described_class.new(conversation: conversation, agent_inbox: agent_inbox, reply_to_message_id: lida.id).perform

    expect(conversation.reload).to have_attributes(ai_assignee: agent_bot, assignee_id: nil, bot_handoff_waiting?: false)
    expect(eventos).to be_empty
    expect(notas).to be_empty
    expect(publicas).to be_empty
  end

  it 'a regra leva a outro agente de IA: a nota sai mesmo assim, para alguém da equipe ver' do
    outro = create(:agent_bot, account: account)
    allow(conversation).to receive(:bot_handoff!) { conversation.update!(ai_assignee: outro) }

    perform

    expect(notas).to eq(['Ana é uma pessoa próxima de Marina, então não respondi. Quem puder, responda por aqui.'])
  end

  it 'a equipe já respondeu esta mensagem: cala por isso, sem passar nada nem perguntar ao modelo', :aggregate_failures do
    Autonomia::Agents::Fase2.ligar!(account)
    pergunta = conversation.messages.incoming.last
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, sender: marina, content: 'Bora!')

    described_class.new(conversation: conversation, agent_inbox: agent_inbox, reply_to_message_id: pergunta.id).perform

    expect(Autonomia::Agents::Operate::AssuntoComPessoaProxima).not_to have_received(:new)
    expect(eventos).to be_empty
    expect(notas).to be_empty
  end

  context 'when the message is about the business' do
    let(:da_empresa) { true }

    it 'responde, com a regra de não oferecer', :aggregate_failures do
      expect(perform.status).to eq(:replied)

      expect(publicas.pluck(:content)).to eq(['A jaqueta está R$ 189.'])
      expect(Autonomia::Agents::Answerer).to have_received(:new)
        .with(hash_including(contexto_do_turno: include(Autonomia::Agents::QuemFala::PROXIMA)))
      expect(notas).to be_empty
    end
  end

  # #4010: a dona marcada como próxima responde ao aviso da venda.
  context 'with an alert sent to her WhatsApp in the last 24 hours' do
    let(:inbox) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => '5511999990000' }).inbox }

    it 'é atendida, com a regra da equipe', :aggregate_failures do
      contact.update!(custom_attributes: { 'waha_whatsapp_chat_id' => '551187654321@c.us', 'waha_whatsapp_jid' => '551187654321@c.us' })
      Crm::AvisoNoWhatsapp::Marca.gravar(account.id, '+5511987654321', 'caso' => 'direct_stopped', 'inbox_id' => inbox.id)

      expect(perform.status).to eq(:replied)

      expect(Autonomia::Agents::Operate::AssuntoComPessoaProxima).not_to have_received(:new)
      expect(Autonomia::Agents::Answerer).to have_received(:new)
        .with(hash_including(contexto_do_turno: include(Autonomia::Agents::QuemFala::DA_EQUIPE, "/settings/inboxes/#{inbox.id}"),
                             link_do_aviso: end_with("/settings/inboxes/#{inbox.id}")))
    end

    it 'o pedido de um cliente do mesmo WhatsApp não leva o link nem a regra' do
      contact.update!(relacao: :interessado, custom_attributes: { 'waha_whatsapp_chat_id' => '5521911112222@c.us' })
      Crm::AvisoNoWhatsapp::Marca.gravar(account.id, '+5511987654321', 'caso' => 'direct_stopped', 'inbox_id' => inbox.id)

      perform

      expect(Autonomia::Agents::Answerer).to have_received(:new) do |**pedido|
        expect(pedido).not_to have_key(:link_do_aviso)
        expect(pedido[:contexto_do_turno].to_s).not_to include(Autonomia::Agents::QuemFala::DA_EQUIPE)
      end
    end
  end

  it 'com a flag desligada, responde como antes, mesmo com a marca gravada', :aggregate_failures do
    account.disable_features!('agente_sabe_quem_fala')

    expect(perform.status).to eq(:replied)

    expect(Autonomia::Agents::Operate::AssuntoComPessoaProxima).not_to have_received(:new)
    expect(Autonomia::Agents::Answerer).to have_received(:new) do |**pedido|
      expect(pedido[:contexto_do_turno].to_s).not_to include('próximo do dono')
    end
  end

  it 'quem não é próximo não passa pela pergunta' do
    contact.update!(relacao: :interessado)

    expect(perform.status).to eq(:replied)
    expect(Autonomia::Agents::Operate::AssuntoComPessoaProxima).not_to have_received(:new)
  end
end
