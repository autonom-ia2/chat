require 'rails_helper'

# #4161: a retomada e o retorno combinado acompanham a troca de número da ficha, com a regra de Carteira::CorteDoHistorico. O que a equipe lê e
# qualquer outra conversa ficam como sempre. Os dados são fictícios.
RSpec.describe Crm::Ai::ContextBuilder, :aggregate_failures do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:inbox) { create_crm_whatsapp_api_inbox(account: account, members: [admin]) }
  let(:contact) { account.contacts.create!(name: 'Ana', phone_number: '+5511987654321') }
  let(:conversation) { create_crm_conversation(account: account, inbox: inbox, contact: contact) }
  let(:pipeline) { create_crm_pipeline(account: account, user: admin).first }
  let(:card) do
    account.crm_cards.create!(pipeline: pipeline, stage: pipeline.stages.first, title: 'Pedido', contact: contact, inbox: inbox,
                              primary_conversation: conversation, metadata: { 'ai' => { 'summary' => 'resumo da conversa inteira' } })
  end

  def disse(texto, conversa = conversation)
    create(:message, account: account, inbox: conversa.inbox, conversation: conversa, message_type: :incoming, sender: contact, content: texto)
  end

  def consultou!(conversa = conversation) = Carteira::Confirmacao.mostrou?(conversa.contact_inbox, account)

  def trocou_de_numero!
    travel 1.minute
    contact.reload.update!(additional_attributes: { Carteira::NumeroDaConversa::TROCOU_EM => Time.current.to_f })
    travel 1.minute
  end

  def lido(para: conversation) = described_class.new(card: card.reload, para: para&.reload).perform
  def textos(contexto) = contexto[:recent_messages].pluck(:content)

  before { disse('de antes') }

  it 'quem escreve ao cliente lê a partir da troca, sem o resumo da conversa inteira; a equipe lê tudo' do
    consultou!
    trocou_de_numero!
    disse('de agora')

    expect(textos(lido)).to eq(['de agora'])
    expect(lido[:summary]).to eq('')
    expect(textos(lido(para: nil))).to eq(['de antes', 'de agora'])
    expect(lido(para: nil)[:summary]).to eq('resumo da conversa inteira')
  end

  it 'na outra conversa do card, só corta aquela em que houve consulta' do
    outra = create_crm_conversation(account: account, inbox: create_crm_inbox(account: account), contact: contact)
    Crm::CardConversation.create!(account: account, card: card, conversation: outra)
    disse('na outra', outra)
    consultou!
    trocou_de_numero!

    expect(textos(lido(para: outra))).to eq(['na outra'])
  end

  # Estes leitores valem para todas as contas.
  describe 'o resultado é idêntico ao de sempre' do
    def de_sempre = described_class.new(card: card.reload).perform

    before { travel 1.minute }

    it 'sem consulta e sem troca, só com a troca, e com a consulta depois dela' do
      expect(lido).to eq(de_sempre)
      trocou_de_numero!
      expect(lido).to eq(de_sempre)
      consultou!
      expect(lido).to eq(de_sempre)
    end

    it 'com a consulta e sem a troca' do
      consultou!
      expect(lido).to eq(de_sempre)
      expect(textos(lido)).to eq(['de antes'])
    end
  end

  describe 'quem usa' do
    let(:compositor) { instance_double(Crm::Ai::FollowUpComposer, perform: { 'should_send' => false }) }
    let(:contextos) { [] }

    before do
      credencial = { api_key: 'sk-test', api_base: 'https://api.openai.com', source: :system }
      allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(instance_double(Crm::Ai::CredentialResolver, resolve: credencial))
      allow(Crm::Ai::FollowUpComposer).to receive(:new) do |context:, **|
        contextos << context
        compositor
      end
    end

    def follow_up(origem)
      account.crm_follow_ups.create!(card: card, conversation: conversation, contact: contact, title: 'Retornar', due_at: 10.minutes.ago,
                                     timezone: 'UTC', automation_mode: :auto_send_message, created_by: admin,
                                     metadata: { 'source' => origem, 'touch' => 1, 'message_body' => '...' })
    end

    def compor_as_duas!
      Crm::FollowUps::AutoFollowupRunner.new(follow_up: follow_up('ai_followup')).send(:compose)
      Crm::FollowUps::CallbackRunner.new(follow_up: follow_up('ai_callback')).send(:compose)
    end

    # Só o agente do seguro grava a consulta: nas outras contas ela nunca existe.
    it 'na conta que não é de seguro, a ficha troca de número e as duas mensagens recebem o mesmo de sempre' do
      trocou_de_numero!
      compor_as_duas!

      expect(contextos.size).to eq(2)
      expect(contextos).to all(eq(described_class.new(card: card.reload).perform))
      expect(contextos.map { |contexto| [contexto[:summary], textos(contexto)] }).to all(eq(['resumo da conversa inteira', ['de antes']]))
      expect(Carteira::Confirmacao.count).to eq(0)
    end

    it 'a retomada automática e o retorno combinado, e sem nada depois da troca não há frase para citar' do
      consultou!
      trocou_de_numero!
      compor_as_duas!

      expect(contextos.size).to eq(2)
      expect(contextos.map { |contexto| [contexto[:summary], contexto[:recent_messages]] }).to all(eq(['', []]))
      expect(Crm::Ai::QuoteVerifier.new(quote: 'de antes', messages: [])).not_to be_verified
    end

    it 'a composição que o pré-voo gravou antes da troca não é reusada; a de depois é' do
      consultou!
      trocou_de_numero!
      runner = Crm::FollowUps::CallbackRunner.new(follow_up: follow_up('ai_callback'))

      expect(runner.send(:trocou_de_numero?, 5.minutes.ago)).to be(true)
      expect(runner.send(:trocou_de_numero?, Time.current)).to be(false)
    end
  end
end
