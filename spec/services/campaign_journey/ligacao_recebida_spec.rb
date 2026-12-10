require 'rails_helper'

# #3637 (item 3): a ligação que o cliente fez depois da campanha é resposta: atendida, ou perdida com o painel acompanhando
# (o registro Call existe). A perdida que ninguém viu e a feita pela equipe não são, e a conversa sem ligação continua igual.
RSpec.describe CampaignJourney::LigacaoRecebida do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }
  let(:inbox) { create_whatsapp_api_inbox(account: account) }
  let(:contact) { create(:contact, account: account, phone_number: '+5511987654321') }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact) }

  around do |example|
    with_modified_env(CAMPAIGN_JOURNEY_ENABLED: 'true') { example.run }
  end

  # Como o conector (recebida) e o painel (feita) gravam a linha: escrita interna, senão o ContractGuard tira o resumo.
  # `resumo` e `extras` sempre como hash posicional: o helper não tem keyword (chave string sem chaves vira keyword).
  def linha(resumo = {}, extras = {})
    atributos = { 'waha_call_summary' => { 'call_id' => SecureRandom.hex(4), 'outcome' => 'missed', 'is_video' => false,
                                           'at' => Time.current.iso8601 }.merge(resumo) }.merge(extras)
    mensagem = build(:message, account: account, inbox: inbox, conversation: conversation, message_type: :activity,
                               content: 'Ligação de voz perdida', content_attributes: atributos)
    Waha::RichNative::InternalWrite.mark!(mensagem).save!
    mensagem
  end

  # O painel acompanhou a ligação (`ligacoes_no_painel`): o registro dela existe, ligado à linha.
  def no_painel(linha)
    create(:call, conversation: conversation, message: linha, provider: :waha, status: 'no_answer')
    linha
  end

  def mensagem(tipo, conteudo = 'Tenho interesse')
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: tipo, content: conteudo)
  end

  describe '.linha? e .linhas' do
    it 'a recebida, atendida ou não, é linha; a feita pela equipe, a escondida e a mensagem comum não' do
      perdida = linha
      atendida = linha('outcome' => 'accepted', 'ended' => true, 'agente' => 'Marina', 'duracao' => 95)
      feita = linha('outcome' => 'accepted', 'direcao' => 'saida', 'agente' => 'Marina', 'feita_por' => 'Marina')
      escondida = linha({}, Waha::RichNative::Inbound::HIDDEN_KEY => true)
      texto = mensagem(:incoming)

      expect([perdida, atendida, feita, escondida, texto].map { |m| described_class.linha?(m) }).to eq([true, true, false, false, false])
      expect(described_class.linhas(conversation.messages).pluck(:id)).to contain_exactly(perdida.id, atendida.id)
    end

    it 'resposta: a mensagem recebida e a linha da recebida que conta; a enviada e a nota privada não' do
      nota = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing,
                              private: true, content: 'nota')

      expect(described_class.resposta?(mensagem(:incoming))).to be(true)
      expect(described_class.resposta?(no_painel(linha))).to be(true)
      expect(described_class.resposta?(mensagem(:outgoing))).to be(false)
      expect(described_class.resposta?(nota)).to be(false)
    end

    it 'a perdida só conta com o painel; a atendida conta sempre; a feita pela equipe nunca' do
      sem_painel = linha
      com_painel = no_painel(linha)
      atendida = linha('outcome' => 'accepted', 'ended' => true)
      feita = no_painel(linha('direcao' => 'saida', 'outcome' => 'accepted'))

      expect([sem_painel, com_painel, atendida, feita].map { |m| described_class.conta?(m) }).to eq([false, true, true, false])
      expect(described_class.respostas(conversation.messages).pluck(:id)).to contain_exactly(com_painel.id, atendida.id)
    end
  end

  describe 'respondeu (CampaignJourney::ReplyMarker)' do
    let(:campaign) do
      create_whatsapp_api_campaign(account: account, user: user, inbox: inbox, label: account.labels.create!(title: 'clientes_wa'))
    end

    before do
      WhatsappApiCampaignRecipient.create!(whatsapp_api_campaign: campaign, account: account, inbox: inbox, contact: contact,
                                           status: :sent, sent_at: 3.hours.ago)
    end

    def marca
      conversation.reload.additional_attributes['campaign']
    end

    it 'a ligação perdida do cliente depois do envio, com o painel, marca a conversa com a campanha' do
      CampaignJourney::ReplyMarker.new(no_painel(linha)).perform

      expect(marca).to include('source_id' => "campaign:whatsapp_api:#{campaign.id}")
    end

    it 'a perdida que ninguém viu (caixa sem o painel) não marca: o cliente segue no reenvio, como antes' do
      expect(CampaignJourney::ReplyMarker.new(linha).perform).to be(false)
      expect(marca).to be_nil
    end

    it 'a ligação atendida também' do
      CampaignJourney::ReplyMarker.new(linha('outcome' => 'accepted', 'ended' => true, 'duracao' => 60)).perform

      expect(marca).to include('source_id' => "campaign:whatsapp_api:#{campaign.id}")
    end

    it 'a ligação feita pela equipe não é resposta' do
      expect(CampaignJourney::ReplyMarker.new(linha('direcao' => 'saida', 'outcome' => 'accepted')).perform).to be(false)
      expect(marca).to be_nil
    end

    it 'sem ligação, igual a hoje: a mensagem do cliente marca e a da equipe não' do
      expect(CampaignJourney::ReplyMarker.new(mensagem(:outgoing, 'Oi, tudo bem?')).perform).to be(false)
      expect(marca).to be_nil

      CampaignJourney::ReplyMarker.new(mensagem(:incoming)).perform
      expect(marca).to include('source_id' => "campaign:whatsapp_api:#{campaign.id}")
    end

    it 'a marca da ligação não põe o opt-out na fila: quem põe é o resumo pronto (Waha::Ligacoes::ResumoJob)' do
      conversation.messages.create!(account_id: account.id, inbox_id: inbox.id, message_type: :outgoing, content: 'Oferta',
                                    additional_attributes: { 'whatsapp_api_campaign_id' => campaign.id }, created_at: 1.hour.ago)
      recebida = linha
      create(:call, conversation: conversation, message: recebida, provider: :waha, status: 'completed', started_at: Time.current,
                    meta: { 'resumo' => { 'estado' => 'pronto', 'quis' => 'Parar de receber', 'combinado' => '' } })
      # A ligação é elegível: sem a regra do ReplyMarkJob, ela iria ao opt-out por ali também.
      expect(CampaignJourney::OptOutReply.new(recebida.reload)).to be_applicable

      expect { CampaignJourney::ReplyMarkJob.perform_now(recebida.id) }.not_to have_enqueued_job(CampaignJourney::OptOutReplyJob)
      expect(marca).to include('source_id' => "campaign:whatsapp_api:#{campaign.id}")
    end

    it 'o aviso da linha (listener) põe a marca na fila só para a ligação recebida que conta' do
      listener = CampaignJourney::ReplyMarkListener.instance
      evento = ->(m) { Events::Base.new(Events::Types::MESSAGE_CREATED, Time.zone.now, message: m) }
      atendida = linha('outcome' => 'accepted')
      tocando = linha('outcome' => 'ringing')
      feita = linha('direcao' => 'saida', 'outcome' => 'accepted')

      expect { listener.message_created(evento.call(atendida)) }
        .to have_enqueued_job(CampaignJourney::ReplyMarkJob).with(atendida.id)
      expect { listener.message_created(evento.call(tocando)) }.not_to have_enqueued_job(CampaignJourney::ReplyMarkJob)
      expect { listener.message_created(evento.call(feita)) }.not_to have_enqueued_job(CampaignJourney::ReplyMarkJob)
    end

    it 'a linha que nasce tocando conta quando o painel cria o registro, ou quando vira atendida no celular' do
      listener = CampaignJourney::ReplyMarkListener.instance
      com_painel = linha('outcome' => 'ringing')
      call = no_painel(com_painel).call
      sem_painel = linha('outcome' => 'ringing')
      feita = no_painel(linha('direcao' => 'saida', 'outcome' => 'ringing')).call

      expect { listener.ligacao_recebida(Events::Base.new(Events::Types::LIGACAO_RECEBIDA, Time.zone.now, call: call)) }
        .to have_enqueued_job(CampaignJourney::ReplyMarkJob).with(com_painel.id)
      expect { listener.ligacao_recebida(Events::Base.new(Events::Types::LIGACAO_RECEBIDA, Time.zone.now, call: feita)) }
        .not_to have_enqueued_job(CampaignJourney::ReplyMarkJob)

      atualizada = lambda do |m|
        Events::Base.new(Events::Types::MESSAGE_UPDATED, Time.zone.now, message: m, previous_changes: m.previous_changes)
      end
      sem_painel.update!(content: 'Ligação de voz perdida')
      expect { listener.message_updated(atualizada.call(sem_painel)) }.not_to have_enqueued_job(CampaignJourney::ReplyMarkJob)

      Waha::RichNative::InternalWrite.mark!(sem_painel)
      sem_painel.update!(content_attributes: sem_painel.content_attributes.merge(
        'waha_call_summary' => sem_painel.content_attributes['waha_call_summary'].merge('outcome' => 'accepted')
      ))
      expect { listener.message_updated(atualizada.call(sem_painel)) }
        .to have_enqueued_job(CampaignJourney::ReplyMarkJob).with(sem_painel.id)
      CampaignJourney::ReplyMarkJob.perform_now(sem_painel.id)
      expect(marca).to include('source_id' => "campaign:whatsapp_api:#{campaign.id}")
    end
  end
end
