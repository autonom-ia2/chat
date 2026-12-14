require 'rails_helper'

# #3299 (decisão do Rodrigo, 01/12: "só passa com motivo"): toda passagem para pessoa grava o porquê, interno. Os quatro
# jeitos: o gatilho do funil atendido (a IA da Atribuição), a frase fixa do caminho do sistema, nada na pessoa que fez à
# mão, e a automação (no nome dela, não no de quem a ligou).
RSpec.describe Crm::Passagens::Razao do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator, name: 'Adm') }
  let(:ana) { create(:user, account: account, role: :agent, name: 'Ana Vendas') }
  let(:inbox) { create(:inbox, account: account, enable_auto_assignment: false) }
  let(:bot) { create(:agent_bot, account: account, name: 'Robô') }
  let(:contact) { create(:contact, account: account) }
  let(:vendas) { create_crm_pipeline(account: account, user: admin, name: 'Vendas') }

  before do
    allow(Crm::Config).to receive(:enabled?).and_return(true)
    create(:agent_bot_inbox, inbox: inbox, agent_bot: bot)
    create(:inbox_member, inbox: inbox, user: ana)
    allow(OnlineStatusTracker).to receive(:get_available_users).and_return({ ana.id.to_s => 'online' })
  end

  after { Current.reset }

  def conversa_do_robo
    conversation = create(:conversation, account: account, inbox: inbox, contact: contact, status: :open).reload
    conversation.update!(ai_assignee: bot, assignee: nil)
    conversation
  end

  def card_em(conversation)
    pipeline, stage = vendas
    card = account.crm_cards.create!(pipeline: pipeline, stage: stage, contact: contact, title: pipeline.name,
                                     primary_conversation: conversation, inbox: conversation.inbox)
    Crm::CardConversation.find_or_create_by!(account: account, card: card, conversation: conversation).update!(focused_at: Time.current)
    stage.update!(metadata: { 'ai_handoff' => { 'enabled' => true, 'handoff_mode' => 'r2_direct' } })
    Crm::InboxAgentAccess.create!(account: account, inbox: inbox, user: ana, all_pipelines: false)
                         .agent_pipelines.create!(account: account, pipeline: pipeline)
    card
  end

  def atribuir(conversation, user)
    Conversations::AssignmentService.new(conversation: conversation.reload, assignee_id: user.id).perform
  end

  def passagem(conversation)
    Crm::Passagem.where(conversation_id: conversation.id, para_type: 'User').order(:id).last
  end

  describe '.fixa' do
    # Pega: frase fixa no idioma errado, ou frase inventada para quem fez à mão.
    it 'dá a frase do caminho do sistema no idioma da conta e nada para a pessoa', :aggregate_failures do
      account.update!(locale: 'pt_BR')

      expect(described_class.fixa(account, 'robo_desligado')).to eq(I18n.t('crm.passagens.razoes.robo_desligado', locale: :pt_BR))
      expect(described_class.fixa(account, 'atribuicao')).to be_nil
      expect(described_class.fixa(account, 'ficou_ao_enviar')).to be_nil
    end

    # Pega: conta em 'pt' (o enum aceita) gravando a frase em inglês, porque o catálogo 'pt' não tem a chave.
    it "conta em 'pt' recebe a frase em pt_BR" do
      account.update!(locale: 'pt')

      expect(described_class.fixa(account, 'rodizio')).to eq(I18n.t('crm.passagens.razoes.rodizio', locale: :pt_BR))
    end
  end

  # A automação passando a conversa para um agente de IA grava a passagem sem frase (Autonomia::Agents::PassarParaIa).
  it 'a passagem da automação sem frase lê a automação que está agindo' do
    automacao = create(:autonomia_automacao, account: account, nome: 'Bia assume', ligada_por: admin)

    colunas = Autonomia::Automacao::Ato.da(automacao.id) { described_class.colunas(account, 'automacao', nil, nil) }

    expect(colunas).to eq(razao: I18n.t('crm.passagens.razoes.automacao', nome: 'Bia assume'), detalhes: { 'automacao_id' => automacao.id })
  end

  # Jeito 3: quem fez à mão sabe por quê; nada muda.
  it 'a pessoa que atribui à mão: atribuição no nome dela, sem frase', :aggregate_failures do
    conversa = conversa_do_robo
    Current.user = admin

    atribuir(conversa, ana)

    expect(passagem(conversa)).to have_attributes(motivo: 'atribuicao', pedida_por_type: 'User', pedida_por_id: admin.id, razao: nil)
  end

  # Jeito 4: a automação nova age com o login de quem a ligou; a passagem não pode sair no nome dessa pessoa.
  it 'a automação nova: passagem da automação, com o nome e o gatilho, e sem quem a ligou', :aggregate_failures do
    conversa = conversa_do_robo
    automacao = create(:autonomia_automacao, account: account, nome: 'Atribuir à dona', ligada_por: admin)
    versao = create(:autonomia_automacao_versao, automacao: automacao, numero: 1)
    execucao = create(:autonomia_automacao_execucao, versao: versao, chave_gatilho: 'card.entrou_na_etapa',
                                                     evento: 'card.entrou_na_etapa:42:2026-12-01T17:02:47Z')
    Current.user = admin

    Autonomia::Automacao::Ato.da(automacao.id, execucao_id: execucao.id) { atribuir(conversa, ana) }

    registro = passagem(conversa)
    expect(registro).to have_attributes(motivo: 'automacao', pedida_por_type: nil, pedida_por_id: nil)
    expect(registro.razao).to eq(I18n.t('crm.passagens.razoes.automacao_com_gatilho', nome: 'Atribuir à dona', gatilho: 'card.entrou_na_etapa'))
    expect(registro.detalhes).to include('automacao_id' => automacao.id, 'execucao_id' => execucao.id, 'gatilho' => 'card.entrou_na_etapa')
  end

  it 'a automação antiga do Chatwoot: passagem da automação, com o nome da regra' do
    conversa = conversa_do_robo
    regra = create(:automation_rule, account: account, name: 'Vendas para a Ana')
    Current.executed_by = regra

    atribuir(conversa, ana)

    expect(passagem(conversa)).to have_attributes(motivo: 'automacao', pedida_por_type: nil,
                                                  detalhes: include('automation_rule_id' => regra.id))
  end

  # Jeito 2: o robô saiu da caixa; a passagem e o card dizem isso, em vez do motivo vazio.
  it 'o robô desligado: frase fixa na passagem e na linha do tempo do card', :aggregate_failures do
    conversa = conversa_do_robo
    card = card_em(conversa)

    conversa.bot_handoff!(keep_bot: false)

    frase = described_class.fixa(account, 'robo_desligado')
    expect(passagem(conversa)).to have_attributes(motivo: 'robo_desligado', razao: frase)
    expect(card.activities.where(event_type: 'ai_handoff').last.payload).to include('reason' => frase)
  end

  # Jeito 1: o gatilho do funil atendido, com a explicação da IA e o texto do gatilho que valia.
  it 'a IA da Atribuição: a explicação e o gatilho vão para a passagem e para o card', :aggregate_failures do
    conversa = conversa_do_robo
    card = card_em(conversa)

    Crm::Entrega.new(conversation: conversa, card: card, motivo: 'ia_crm', origem: 'message',
                     pedido: { razao: 'O cliente pediu um especialista', gatilho: 'o cliente pede uma pessoa' }).call

    expect(passagem(conversa)).to have_attributes(motivo: 'ia_crm', razao: 'O cliente pediu um especialista',
                                                  detalhes: { 'gatilho' => 'o cliente pede uma pessoa' })
    expect(card.activities.where(event_type: 'ai_handoff').last.payload).to include('reason' => 'O cliente pediu um especialista')
  end

  # Pega o defeito medido em produção: ninguém online, a espera não guardava a frase e a fila entregava sem ela.
  it 'a IA da Atribuição sem ninguém online: a espera guarda o porquê e a fila entrega com ele', :aggregate_failures do
    conversa = conversa_do_robo
    card = card_em(conversa)
    allow(OnlineStatusTracker).to receive(:get_available_users).and_return({})

    Crm::Entrega.new(conversation: conversa, card: card, motivo: 'ia_crm', origem: 'message',
                     pedido: { razao: 'O agente avisou que vai passar', gatilho: '' }).call
    expect(Crm::Entrega::Marca.dados(conversa.reload)).to include('razao' => 'O agente avisou que vai passar')

    allow(OnlineStatusTracker).to receive(:get_available_users).and_return({ ana.id.to_s => 'online' })
    Crm::Ai::HandoffDrainJob.perform_now

    expect(conversa.reload.assignee_id).to eq(ana.id)
    expect(passagem(conversa)).to have_attributes(razao: 'O agente avisou que vai passar',
                                                  detalhes: { 'gatilho' => I18n.t('crm.passagens.gatilho_vazio') })
  ensure
    ActiveRecord::Base.connection.execute('SELECT pg_advisory_unlock_all()')
  end
end
