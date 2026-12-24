require 'rails_helper'

# #4161: a retomada e o retorno combinado acompanham a troca de número da ficha, com a regra de Carteira::CorteDoHistorico. O que a equipe lê e
# qualquer outra conversa ficam como sempre. Os dados são fictícios.
RSpec.describe Crm::Ai::ContextBuilder, :aggregate_failures do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  # Por QR Code, em que a conversa segue a mesma quando a ficha troca de número.
  let(:inbox) do
    create_crm_whatsapp_api_inbox(account: account, members: [admin]).tap do |caixa|
      caixa.channel.update!(additional_attributes: caixa.channel.additional_attributes.merge('provider' => 'waha', 'session' => 'corretora'))
    end
  end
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

  def outro_card(titulo)
    account.crm_cards.create!(pipeline: pipeline, stage: pipeline.stages.first, title: titulo, contact: contact, inbox: inbox,
                              primary_conversation: conversation)
  end

  # O que o modelo recebe para escrever ao cliente.
  def enviado(contexto) = JSON.parse(Crm::Ai::FollowUpComposer.new(card: card, client: nil, context: contexto).send(:user_input))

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

  it 'o título do card e os outros pedidos de antes não vão ao texto; os de agora vão' do
    consultou!
    card
    outro_card('Pedido de antes')
    trocou_de_numero!
    outro_card('Pedido de agora')

    expect(enviado(lido)['card']['title']).to eq('')
    expect(enviado(lido)['other_subjects'].pluck('title')).to eq(['Pedido de agora'])
    expect(enviado(lido(para: nil))['card']['title']).to eq('Pedido')
    expect(enviado(lido(para: nil))['other_subjects'].pluck('title')).to eq(['Pedido de agora', 'Pedido de antes'])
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

    def follow_up(origem, **dados)
      account.crm_follow_ups.create!(card: card, conversation: conversation, contact: contact, title: 'Retornar', due_at: 10.minutes.ago,
                                     timezone: 'UTC', automation_mode: :auto_send_message, created_by: admin,
                                     metadata: { 'source' => origem, 'touch' => 1, 'message_body' => '...' }.merge(dados.stringify_keys))
    end

    # O que o pré-voo grava, e o que o envio aproveita dele.
    def gravar_composicao!(retorno)
      marca = { 'estado' => 'pronto', 'at' => Time.current.iso8601(6), 'due_at' => Crm::FollowUps::Preflight.horario(retorno),
                'composicao' => { 'message_body' => 'oi' }, 'candidatos' => [] }
      retorno.update!(metadata: retorno.metadata.merge('preflight' => marca))
    end

    def composicao_reusada(retorno)
      runner = Crm::FollowUps::CallbackRunner.new(follow_up: retorno)
      runner.instance_variable_set(:@send_mode, :choose_template)
      runner.instance_variable_set(:@candidates, [])
      runner.send(:composicao_gravada)
    end

    def compor!(runner)
      runner.instance_variable_set(:@send_mode, :free_form)
      runner.instance_variable_set(:@candidates, [])
      runner.send(:compose)
    end

    def compor_as_duas!
      compor!(Crm::FollowUps::AutoFollowupRunner.new(follow_up: follow_up('ai_followup')))
      compor!(Crm::FollowUps::CallbackRunner.new(follow_up: follow_up('ai_callback')))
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
      disse('quero saber do meu seguro')
      consultou!
      trocou_de_numero!
      compor_as_duas!

      expect(contextos.size).to eq(2)
      expect(contextos.map { |contexto| [contexto[:summary], contexto[:recent_messages]] }).to all(eq(['', []]))
      frase = { quote: 'quero saber do meu seguro' }
      expect(Crm::Ai::QuoteVerifier.new(**frase, messages: lido[:recent_messages])).not_to be_verified
      expect(Crm::Ai::QuoteVerifier.new(**frase, messages: lido(para: nil)[:recent_messages])).to be_verified
    end

    it 'a ficha que troca de número enquanto a IA escreve: o texto não sai, e a mensagem é composta de novo' do
      disse('quero saber do meu seguro')
      consultou!
      retorno = follow_up('ai_callback')
      allow(compositor).to receive(:perform) do
        trocou_de_numero!
        { 'should_send' => true, 'confidence' => 0.9, 'open_loop_source' => 'quero saber do meu seguro', 'message_body' => 'oi' }
      end

      resultado = nil
      expect { resultado = Crm::FollowUps::CallbackRunner.new(follow_up: retorno).perform }.not_to change(Message, :count)
      expect(resultado).to have_attributes(status: :failed, error: 'mudou_de_numero', retry_at: be_present)
      expect(retorno.reload.metadata).not_to have_key('callback_retries')

      compor!(Crm::FollowUps::CallbackRunner.new(follow_up: retorno))
      expect(contextos.map { |contexto| textos(contexto) }).to eq([['de antes', 'quero saber do meu seguro'], []])
    end

    it 'a retomada também percebe a troca no meio' do
      consultou!
      runner = Crm::FollowUps::AutoFollowupRunner.new(follow_up: follow_up('ai_followup'))
      compor!(runner)
      expect(runner.send(:mudou_de_numero_no_meio?)).to be(false)

      trocou_de_numero!
      expect(runner.send(:mudou_de_numero_no_meio?)).to be(true)
    end

    it 'a sugestão para a equipe, no modo lembrete, lê tudo' do
      consultou!
      trocou_de_numero!
      runner = Crm::FollowUps::AutoFollowupRunner.new(follow_up: follow_up('ai_followup'))
      allow(runner).to receive(:reminder_mode?).and_return(true)
      compor!(runner)

      expect(contextos.map { |contexto| [contexto[:summary], textos(contexto)] }).to eq([['resumo da conversa inteira', ['de antes']]])
    end

    it 'o pedido de retorno guardado não vai ao texto depois da troca' do
      consultou!
      retorno = Crm::FollowUps::CallbackRunner.new(follow_up: follow_up('ai_callback', requested_at_text: 'sexta, sobre o carro'))
      expect(retorno.send(:composer_context)['requested_at_text']).to eq('sexta, sobre o carro')

      trocou_de_numero!
      expect(retorno.send(:composer_context)['requested_at_text']).to be_nil
    end

    it 'o lembrete de um card de antes fica com a equipe; o de um card de agora sai como sempre' do
      consultou!
      lembrete = follow_up('service_reminder', kind: 'payment_due')
      expect(Crm::FollowUps::CallbackRunner.new(follow_up: lembrete).precondition_fallback_reason).to be_nil

      trocou_de_numero!
      expect(Crm::FollowUps::CallbackRunner.new(follow_up: lembrete).perform).to have_attributes(status: :fallback, error: 'mudou_de_numero')
      expect(Crm::FollowUps::EnvioForaDaJanela.aviso('mudou_de_numero')).to include(I18n.t('crm.service_reminders.aviso.mudou_de_numero'))

      lembrete.update!(card: outro_card('Pedido de agora'))
      expect(Crm::FollowUps::CallbackRunner.new(follow_up: lembrete.reload).precondition_fallback_reason).to be_nil
    end

    it 'sem consulta do seguro antes da troca, o lembrete do card de antes sai como sempre: a corretora só corrigiu o telefone' do
      lembrete = follow_up('service_reminder', kind: 'payment_due')
      trocou_de_numero!
      expect(Crm::FollowUps::CallbackRunner.new(follow_up: lembrete.reload).precondition_fallback_reason).to be_nil

      consultou!
      expect(Crm::FollowUps::CallbackRunner.new(follow_up: lembrete.reload).precondition_fallback_reason).to be_nil
    end

    it 'o modelo com os dados do card não sai para um card de antes' do
      runner = Crm::FollowUps::CallbackRunner.new(follow_up: follow_up('ai_callback'))
      runner.instance_variable_set(:@send_mode, :choose_template)
      recusou = { 'should_send' => false, 'decline_reason' => 'no_fitting_template' }
      consultou!
      expect(runner.precisa_do_modelo_do_tipo?(recusou)).to be(true)

      trocou_de_numero!
      expect(runner.precisa_do_modelo_do_tipo?(recusou)).to be(false)
    end

    it 'a composição que o pré-voo gravou antes da troca não é reusada; a de depois é' do
      consultou!
      retorno = follow_up('ai_callback')
      gravar_composicao!(retorno)
      expect(composicao_reusada(retorno)).to eq('message_body' => 'oi')

      trocou_de_numero!
      expect(composicao_reusada(retorno)).to be_nil
      gravar_composicao!(retorno)
      expect(composicao_reusada(retorno)).to eq('message_body' => 'oi')
    end
  end
end
