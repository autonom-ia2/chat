require 'rails_helper'
require Rails.root.join('spec/services/waha/rich_native/inbound_context').to_s

# #4265: a mensagem que o cliente mandou por lista de transmissão aparece e avisa a equipe, mas não faz o robô começar a
# conversar. Se ele já atendia aquele cliente nas últimas 24 h, responde como sempre.
RSpec.describe Waha::ListaDeTransmissao do
  include_context 'with a waha inbox and its connector'

  let(:robo) { create(:agent_bot, account: account) }
  let(:por_lista) { { 'waha_broadcast_list' => true } }

  def robo_escreveu(quando)
    create(:message, conversation: conversation, inbox: inbox, account: account, message_type: :outgoing, sender: robo,
                     content: 'Posso ajudar?', created_at: quando)
  end

  def aviso_de(mensagem) = Events::Base.new('message.created', Time.zone.now, message: mensagem)

  describe 'o robô não atendia o cliente' do
    it 'a mensagem aparece inteira, marcada como da equipe' do
      mensagem = from_connector(por_lista, content: 'Promoção de fim de ano')

      expect(mensagem).to have_attributes(content: 'Promoção de fim de ano', message_type: 'incoming', private: false)
      expect(described_class.com_a_equipe?(mensagem)).to be(true)
    end

    it 'não chama a nossa IA' do
      mensagem = from_connector(por_lista)
      allow(Autonomia::Agents::Config).to receive(:enabled?).and_return(true)

      expect { Autonomia::Agents::Operate::MessageListener.instance.message_created(aviso_de(mensagem)) }
        .not_to have_enqueued_job(Autonomia::Agents::Operate::ReplyJob)
    end

    it 'não chama o robô de fora' do
      create(:agent_bot_inbox, inbox: inbox, agent_bot: robo)
      mensagem = from_connector(por_lista)

      expect { AgentBotListener.instance.message_created(aviso_de(mensagem)) }.not_to have_enqueued_job(AgentBots::WebhookJob)
    end

    it 'não manda a saudação' do
      inbox.update!(greeting_enabled: true, greeting_message: 'Oi!')

      expect { from_connector(por_lista) }.not_to(change { conversation.messages.template.count })
    end

    it 'a conversa que esperava o robô fica aberta para a equipe' do
      conversation.update!(status: :pending)

      from_connector(por_lista)

      expect(conversation.reload).to be_open
    end

    it 'a conversa resolvida reabre para a equipe, mesmo com robô na caixa' do
      create(:agent_bot_inbox, inbox: inbox, agent_bot: robo)
      conversation.update!(status: :resolved)

      from_connector(por_lista)

      expect(conversation.reload).to be_open
    end

    it 'sai do nome do robô e aparece em Não atribuídas' do
      conversation.update!(ai_assignee: robo)

      from_connector(por_lista)

      expect(account.conversations.unassigned).to include(conversation)
    end

    it 'a pergunta do cliente que o robô ainda não respondeu segue com ele' do
      conversation.update!(ai_assignee: robo)
      from_connector({}, content: 'Qual o preço?')

      from_connector(por_lista)

      expect(conversation.reload.ai_assignee).to eq(robo)
    end

    it 'a distribuição nova também é chamada' do
      inbox.update!(enable_auto_assignment: true)
      inbox.account.enable_features!('assignment_v2')
      conversation.update!(assignee: nil, ai_assignee: robo)
      allow(AutoAssignment::AssignmentJob).to receive(:enqueue_for_inbox)

      from_connector(por_lista)

      expect(AutoAssignment::AssignmentJob).to have_received(:enqueue_for_inbox).with(inbox.id)
    end

    it 'reaberta por ela, a conversa não dispara a saudação da automação' do
      conversation.update!(status: :resolved)
      from_connector(por_lista)

      expect(Autonomia::Automacao::Escuta.resposta_automatica?(conversation.reload, 'conversa.aberta', nil)).to be(true)
    end

    it 'a que estava aberta com o robô vai para alguém da equipe, se a caixa distribui sozinha' do
      inbox.update!(enable_auto_assignment: true)
      inbox.account.disable_features!('assignment_v2')
      create(:inbox_member, inbox: inbox, user: agent)
      conversation.update!(assignee: nil, ai_assignee: robo)
      allow(OnlineStatusTracker).to receive(:get_available_users).and_return({ agent.id.to_s => 'online' })

      from_connector(por_lista)

      expect(conversation.reload.assignee).to eq(agent)
    end

    %w[conversation_opened conversation_updated].each do |evento|
      it "reaberta por ela, a regra antiga (#{evento}) não responde" do
        conversation.update!(status: :resolved)
        from_connector(por_lista)
        regra = create(:automation_rule, account: account, event_name: evento,
                                         conditions: [{ attribute_key: 'status', filter_operator: 'equal_to', values: ['open'],
                                                        query_operator: nil }],
                                         actions: [{ action_name: 'resolve_conversation', action_params: [] },
                                                   { action_name: 'send_message', action_params: ['Oi!'] }])

        expect { AutomationRules::ActionService.new(regra, account, conversation).perform }
          .not_to(change { conversation.messages.outgoing.count })
      end
    end

    it 'quem espera o cliente responder continua esperando' do
      from_connector(por_lista)
      resposta = from_connector({}, content: 'Sim, pode ser')

      expect(Autonomia::Automacao::Resposta.do_cliente(conversation.contact, connector).ids).to eq([resposta.id])
    end

    it 'a regra de automação não responde, mas ainda põe a etiqueta' do
      regra = create(:automation_rule, account: account, event_name: 'message_created',
                                       actions: [{ action_name: 'send_message', action_params: ['Já te atendo'] },
                                                 { action_name: 'add_label', action_params: ['lista'] }])
      mensagem = from_connector(por_lista)

      expect { AutomationRules::ActionService.new(regra, account, conversation).perform(message: mensagem) }
        .not_to(change { conversation.messages.outgoing.count })
      expect(conversation.reload.label_list).to include('lista')
    end

    it 'a passagem ao agente de IA não trata a lista como o cliente falando' do
      from_connector(por_lista)
      passagem = Autonomia::Agents::Operate::AoReceberPassagem

      expect(passagem.cliente_ativo?(conversation)).to be(false)
      from_connector({}, content: 'Quero saber o preço')
      expect(passagem.cliente_ativo?(conversation)).to be(true)
    end

    it 'a automação livre não começa' do
      expect(Autonomia::Automacao::Escuta.resposta_automatica?(conversation, 'mensagem.criada', from_connector(por_lista))).to be(true)
    end
  end

  describe 'o robô já atendia o cliente' do
    it 'escreveu há menos de 24 h: a mensagem é dele' do
      robo_escreveu(3.hours.ago)
      mensagem = from_connector(por_lista)
      allow(Autonomia::Agents::Config).to receive(:enabled?).and_return(true)

      expect(described_class.com_a_equipe?(mensagem)).to be(false)
      expect { Autonomia::Agents::Operate::MessageListener.instance.message_created(aviso_de(mensagem)) }
        .to have_enqueued_job(Autonomia::Agents::Operate::ReplyJob)
    end

    it 'só mandou uma campanha: fica com a equipe' do
      robo_escreveu(3.hours.ago).update!(additional_attributes: { 'campaign_id' => 1 })

      expect(described_class.com_a_equipe?(from_connector(por_lista))).to be(true)
    end

    it 'escreveu há mais de 24 h: fica com a equipe' do
      robo_escreveu(25.hours.ago)

      expect(described_class.com_a_equipe?(from_connector(por_lista))).to be(true)
    end

    it 'alguém da equipe assumiu depois: fica com a equipe' do
      robo_escreveu(3.hours.ago)
      conversation.update!(assignee: agent)

      expect(described_class.com_a_equipe?(from_connector(por_lista))).to be(true)
    end
  end

  it 'a mensagem seguinte, fora da lista, volta a ser do robô' do
    from_connector(por_lista)
    mensagem = from_connector({}, content: 'Quero saber o preço')
    allow(Autonomia::Agents::Config).to receive(:enabled?).and_return(true)

    expect { Autonomia::Agents::Operate::MessageListener.instance.message_created(aviso_de(mensagem)) }
      .to have_enqueued_job(Autonomia::Agents::Operate::ReplyJob)
  end

  # A pergunta que vai à IA, com as regras da caixa do WhatsApp ligadas e desligadas.
  [false, true].each do |com_flag|
    it "a propaganda que chega no meio do turno não vira a pergunta (regras da caixa #{com_flag ? 'ligadas' : 'desligadas'})" do
      flag_on! if com_flag
      pergunta = from_connector({}, content: 'Qual o preço?')
      from_connector(por_lista, content: 'Promoção de fim de ano')
      agente = criar_principal(account)
      vinculo = Autonomia::Agents::AgentInbox.create!(agent: agente, inbox: inbox, account: account, agent_bot: robo)
      responder = Autonomia::Agents::Operate::Responder.new(conversation: conversation.reload, agent_inbox: vinculo,
                                                            reply_to_message_id: pergunta.id)

      expect(responder.send(:query)).to include('Qual o preço?')
      expect(responder.send(:query)).not_to include('Promoção')
      expect(responder.send(:mensagens_para_ler).map(&:id)).to eq([pergunta.id])
      expect(responder.send(:do_turno_sem_lista).map(&:id)).to eq([pergunta.id])
    end
  end

  it 'só o conector marca: quem manda a chave pela API não cala o robô' do
    mensagem = from_connector({ 'waha_broadcast_list' => true, 'c2y_lista_com_a_equipe' => true }, user: agent)

    expect(mensagem.content_attributes.keys).not_to include('waha_broadcast_list', 'c2y_lista_com_a_equipe')
  end
end
