require 'rails_helper'

# #4087: a trava do teste nos Primeiros passos. O agente desligado responde a uma conversa só, e mais nada muda.
RSpec.describe Autonomia::Agents::Teste do
  subject(:teste) { described_class.new(account) }

  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  # Recarregadas: quem chama a trava acha a conversa no banco, já com o número que o banco deu a ela.
  let(:conversa) { create(:conversation, account: account, inbox: inbox).reload }
  let(:cliente) { create(:conversation, account: account, inbox: inbox).reload }
  let(:operate) { Autonomia::Agents::Operate }
  let(:texto) { 'Oi, Pneus Sul! Vocês podem me atender por aqui?' }
  let(:agente) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Duda', agent_type: 'custom', mode: :manual, status: :draft, enabled: false,
                                     instruction: 'Você é a Duda.')
  end

  around { |exemplo| with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true') { exemplo.run } }

  before do
    account.update!(internal_attributes: { 'autonomia_agents_enabled' => true })
    account.enable_features!('primeiros_passos_conversados')
  end

  def chega(conversation, conteudo)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: conteudo)
  end

  def oi(conversation = conversa, conteudo = texto)
    teste.reconhecer!(conversation, chega(conversation, conteudo).id)
  end

  def comecar
    teste.comecar!(agent: agente, inbox: inbox, texto: texto)
  end

  describe 'enquanto é teste' do
    before { comecar }

    it 'só a conversa que chegou com o texto do link é respondida, e a do cliente segue com a equipe' do
      chega(cliente, 'oi')
      expect(oi).to be(true)

      expect(operate.eligible_agent_inbox(conversa.reload)&.agent).to eq(agente)
      expect(operate.eligible_agent_inbox(cliente.reload)).to be_nil
      expect(cliente.ai_assignee).to be_nil
      expect(create(:conversation, account: account, inbox: inbox).ai_assignee).to be_nil
    end

    it 'texto parecido não é o do link' do
      expect(oi(cliente, 'Oi, vocês podem me atender?')).to be(false)
      expect(operate.eligible_agent_inbox(cliente.reload)).to be_nil
    end

    it 'o "oi" de um teste anterior, ainda na fila, não toma o lugar do certo' do
      antigo = chega(cliente, texto)
      antigo.update_columns(created_at: 1.minute.ago) # rubocop:disable Rails/SkipsModelValidations

      expect(teste.reconhecer!(cliente, antigo.id)).to be(false)
      expect(oi).to be(true)
    end

    it 'o segundo a mandar o mesmo texto é cliente' do
      oi
      expect(oi(cliente)).to be(false)
      expect(operate.eligible_agent_inbox(cliente.reload)).to be_nil
    end

    it 'não vira opção para os colegas nem caixa atendida' do
      oi

      expect(agente.reload).to be_draft
      expect(agente.tem_onde_trabalhar?).to be(false)
      expect(agente.agent_inboxes.kept).to be_empty
      expect(AgentBotInbox.where(inbox_id: inbox.id)).to be_empty
      expect(Autonomia::Agents::QuemAtendeACaixa.vinculos(inbox)).to be_empty
    end

    it 'a marca some: o agente se cala' do
      oi
      account.update!(internal_attributes: account.reload.internal_attributes.except(described_class::CHAVE))

      expect(operate.eligible_agent_inbox(conversa.reload)).to be_nil
    end

    it 'a pessoa da equipe que assume a conversa cala o agente' do
      oi
      conversa.reload.update!(assignee: create(:user, account: account))

      expect(operate.eligible_agent_inbox(conversa.reload)).to be_nil
    end

    it 'em grupo, nunca' do
      allow(Crm::WhatsappGroupDetector).to receive(:group_conversation?).and_return(true)

      expect(oi).to be(false)
    end

    it 'quem volta encontra o mesmo teste' do
      oi
      expect { comecar }.not_to(change { described_class.new(account.reload).marca })
    end
  end

  it 'não era este: a conversa volta para a equipe, e o teste espera a certa' do
    comecar
    teste.assumir!(cliente, chega(cliente, 'Tem pneu?'), como: 'toque')
    expect(operate.eligible_agent_inbox(cliente.reload)&.agent).to eq(agente)

    teste.desfazer!(inbox)

    expect(operate.eligible_agent_inbox(cliente.reload)).to be_nil
    expect(cliente.ai_assignee).to be_nil
    expect(oi(cliente)).to be(false)
    expect(oi).to be(true)
  end

  it 'largou no meio: em 24 h a conversa volta para a equipe' do
    comecar
    expect { oi }.to have_enqueued_job(Autonomia::Agents::VencerTesteJob).with(account.id)

    travel_to(25.hours.from_now) do
      expect(operate.eligible_agent_inbox(conversa.reload)).to be_nil
      Autonomia::Agents::VencerTesteJob.perform_now(account.id)
      expect(conversa.reload.ai_assignee).to be_nil
      expect(account.reload.internal_attributes).not_to have_key(described_class::CHAVE)
    end
  end

  it 'resolvida no meio, também não fica no nome do agente' do
    comecar
    oi
    conversa.reload.update!(status: :resolved)

    travel_to(25.hours.from_now) { Autonomia::Agents::VencerTesteJob.perform_now(account.id) }
    expect(conversa.reload).to have_attributes(ai_assignee: nil, status: 'resolved')
  end

  it 'flag desligada: o agente se cala' do
    comecar
    oi
    account.disable_features!('primeiros_passos_conversados')

    expect(operate.eligible_agent_inbox(Conversation.find(conversa.id))).to be_nil
  end

  it 'pedir de novo tira a conversa de quem ficou com ela no meio' do
    comecar
    oi
    conversa.reload.update!(assignee: create(:user, account: account))
    teste.retomar!(conversa)

    expect(operate.eligible_agent_inbox(conversa.reload)&.agent).to eq(agente)
  end

  it 'antes das 24 h, o job não solta nada' do
    comecar
    oi
    Autonomia::Agents::VencerTesteJob.perform_now(account.id)

    expect(operate.eligible_agent_inbox(conversa.reload)&.agent).to eq(agente)
  end

  it 'ligar: atende a caixa toda, e a conversa do teste segue com ele' do
    comecar
    oi

    expect(teste.ligar!(inbox)).to be_nil

    porta = agente.reload.agent_inboxes.kept.porta.sole
    expect(agente).to be_atende_cliente
    expect(conversa.reload.ai_assignee).to eq(porta.agent_bot)
    expect(operate.eligible_agent_inbox(conversa)).to eq(porta)
    expect(operate.eligible_agent_inbox(cliente.reload)).to eq(porta)
    expect(teste.marca).to be_nil
  end

  it 'ligar no meio da resposta: os pedaços que faltam saem pela porta nova' do
    comecar
    oi
    antigo = described_class.vinculo(conversa.reload)
    teste.ligar!(inbox)

    expect(described_class.vinculo_da_entrega(conversa.reload, antigo.id)).to eq(agente.reload.agent_inboxes.kept.porta.sole)
  end

  it 'o vínculo que saiu da caixa não é o do teste: a entrega dele não segue na porta nova' do
    saiu = Autonomia::Agents::AgentInbox.create!(agent: agente, inbox: inbox, account: account, papel: 'area',
                                                 agent_bot: create(:agent_bot, account: account))
    saiu.update!(deleted_at: 1.second.from_now)
    comecar
    teste.ligar!(inbox)

    expect(described_class.vinculo_da_entrega(conversa.reload, saiu.id)).to be_nil
  end

  it 'ligar não tira a conversa de quem assumiu' do
    comecar
    oi
    pessoa = create(:user, account: account)
    conversa.reload.update!(assignee: pessoa)

    expect(teste.ligar!(inbox)).to be_nil
    expect(conversa.reload.assignee).to eq(pessoa)
  end

  it 'desfazer e ligar valem só para a caixa da tela' do
    comecar
    oi
    outra = create(:inbox, account: account)
    teste.desfazer!(outra)

    expect(teste.ligar!(outra)).to eq(:sem_teste)
    expect(operate.eligible_agent_inbox(conversa.reload)&.agent).to eq(agente)
    expect(agente.reload).to be_draft
  end

  it 'ligar numa caixa não apaga o teste de outro agente em outra' do
    outro = Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'custom', mode: :manual, status: :draft, enabled: false,
                                             instruction: 'Você é a Bia.')
    comecar

    expect(teste.ligar!(create(:inbox, account: account), agent: outro)).to be_nil
    expect(teste.marca_da(inbox)).to be_present
  end

  it 'ligado em outra caixa, o agente não deixa um teste mudo para trás' do
    comecar
    oi

    expect(teste.ligar!(create(:inbox, account: account), agent: agente)).to be_nil
    expect(teste.marca_da(inbox)).to be_nil
    expect(conversa.reload.ai_assignee).to be_nil
  end

  it 'não testa agente que já atende nem caixa que já tem robô' do
    agente.update_columns(status: 2) # rubocop:disable Rails/SkipsModelValidations
    expect(comecar).to be(false)

    agente.update_columns(status: 0) # rubocop:disable Rails/SkipsModelValidations
    create(:agent_bot_inbox, inbox: inbox, account: account, agent_bot: create(:agent_bot, account: account))
    expect(comecar).to be(false)
  end

  describe 'pela fila de resposta' do
    before { comecar }

    let(:pedacos) { %w[Oi! Tudo?].map { |parte| { 'text' => parte, 'type' => 'text', 'delay_ms' => 0 } } }

    def entregar!(conversation, mensagem, vinculo_id)
      conversation.reload.update!(additional_attributes: { 'autonomia_debounce' => { 'pending_message_id' => mensagem.id } })
      Autonomia::Agents::Operate::ChunkedDeliveryJob.perform_now(conversation.id, vinculo_id, mensagem.id, pedacos, 0, {})
      conversation.messages.outgoing.pluck(:content)
    end

    it 'a entrega em pedaços sai na conversa do teste, e na de um cliente não' do
      mensagem = chega(conversa, texto)
      teste.reconhecer!(conversa, mensagem.id)
      vinculo_id = described_class.vinculo(conversa.reload).id

      expect(entregar!(conversa, mensagem, vinculo_id)).to eq(['Oi!'])
      expect(entregar!(cliente, chega(cliente, 'Tem pneu?'), vinculo_id)).to be_empty
    end

    it 'ligou outro agente no meio: a entrega que começou no teste não troca de agente' do
      mensagem = chega(conversa, texto)
      teste.reconhecer!(conversa, mensagem.id)
      vinculo_id = described_class.vinculo(conversa.reload).id
      teste.desfazer!(inbox)
      outro = Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'custom', mode: :manual, status: :draft,
                                               enabled: false, instruction: 'Você é a Bia.')
      Autonomia::Agents::Operate::InboxConnector.new(agent: outro, inbox: inbox, ativar: true).perform(connect: true)

      expect(entregar!(conversa, mensagem, vinculo_id)).to be_empty
    end

    it 'o oi abre o turno do agente, e a mensagem do cliente não abre nenhum' do
      job = Autonomia::Agents::Operate::ReplyJob
      do_cliente = chega(cliente, 'Tem pneu?')
      expect { job.perform_now(cliente.id, do_cliente.id) }.not_to have_enqueued_job(job).with(cliente.id, do_cliente.id, 'settle')

      do_teste = chega(conversa, texto)
      expect { job.perform_now(conversa.id, do_teste.id) }.to have_enqueued_job(job).with(conversa.id, do_teste.id, 'settle')
    end
  end
end
