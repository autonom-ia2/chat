require 'rails_helper'

# #1449: a primeira resposta do cliente a uma mensagem de campanha do WhatsApp pedindo para parar marca o contato
# (origem campaign_reply). Quem decide é o modelo (simulado aqui, sem chamada paga); o spec prova quando ele é chamado,
# o que é gravado em cada decisão e que o texto do cliente nunca vai ao log.
RSpec.describe CampaignJourney::OptOutReply do
  let(:account) { create(:account) }
  let(:client) { instance_double(Crm::Ai::ResponsesClient) }
  let(:channel) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:inbox) { channel.inbox }
  let(:contact) { create(:contact, account: account, phone_number: '+5511987650001') }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact) }
  let(:campaign_text) { 'Oi! Temos condição especial de renovação este mês.' }

  around { |example| with_modified_env('CRM_KANBAN_ENABLED' => 'true', 'CRM_AI_ENABLED' => 'true') { example.run } }

  before do
    allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'k' }))
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(client)
    Redis::Alfred.scan_each(match: 'campaign_journey:opt_out_reply:*') { |key| Redis::Alfred.delete(key) }
  end

  def outgoing(content, attributes: {}, at: 1.hour.ago, to: conversation)
    to.messages.create!(account_id: account.id, inbox_id: to.inbox_id, message_type: :outgoing, content: content,
                        additional_attributes: attributes, created_at: at, updated_at: at)
  end

  def campaign_message(attributes: { 'campaign_id' => 7 }, at: 1.hour.ago, to: conversation)
    outgoing(campaign_text, attributes: attributes, at: at, to: to)
  end

  def incoming(content, at: Time.current, to: conversation, content_attributes: {})
    to.messages.create!(account_id: account.id, inbox_id: to.inbox_id, message_type: :incoming, content: content,
                        sender: to.contact, content_attributes: content_attributes, created_at: at, updated_at: at)
  end

  def model_answers(decision, motivo)
    allow(client).to receive(:create).and_return(text: { pediu_para_parar: decision, motivo: motivo }.to_json)
  end

  it '"sim": marca o contato com a origem campaign_reply, sem autor' do
    campaign_message
    model_answers('sim', 'pedido_explicito_de_parar')

    described_class.new(incoming('Por favor, não me mandem mais isso')).perform

    contact.reload
    expect(contact).to be_opted_out
    expect(contact.opt_out_source).to eq('campaign_reply')
    expect(contact.opted_out_by_id).to be_nil
    expect(contact.additional_attributes['campaign_reply_phone']).to eq('+5511987650001')
  end

  it 'campanha só com mídia: o modelo recebe a mensagem anterior vazia, como texto' do
    outgoing(nil, attributes: { 'campaign_id' => 7 })
    model_answers('nao', 'ambigua')

    described_class.new(incoming('o que é isso?')).perform

    expect(client).to have_received(:create) do |args|
      expect(JSON.parse(args[:input])['previous_message']).to eq('')
    end
  end

  it 'pergunta pela feature própria, com a campanha como contexto, e loga só ids e códigos' do
    campaign_message
    reply = incoming('Por favor, não me mandem mais isso')
    model_answers('sim', 'pedido_explicito_de_parar')
    allow(Rails.logger).to receive(:info)

    described_class.new(reply).perform

    expect(Crm::Ai::ResponsesClient).to have_received(:new).with(hash_including(feature: 'campanha_opt_out', account: account))
    expect(client).to have_received(:create) do |args|
      expect(JSON.parse(args[:input])).to eq('reply' => 'Por favor, não me mandem mais isso', 'previous_message' => campaign_text)
    end
    expect(Rails.logger).to have_received(:info).with(
      "[campaign_journey][opt_out_reply] account=#{account.id} conversation=#{conversation.id} message=#{reply.id} " \
      'decisao=sim motivo=pedido_explicito_de_parar'
    )
    expect(Rails.logger).not_to have_received(:info).with(a_string_including('não me mandem'))
  end

  it '"nao" e "nao_se_aplica" não marcam o contato' do
    campaign_message
    model_answers('nao', 'ambigua')
    described_class.new(incoming('agora não, obrigado')).perform
    expect(contact.reload).not_to be_opted_out

    other = create(:contact, account: account, phone_number: '+5511987650002')
    other_conversation = create(:conversation, account: account, inbox: inbox, contact: other)
    campaign_message(to: other_conversation)
    model_answers('nao_se_aplica', 'sem_texto_interpretavel')
    described_class.new(incoming('👍', to: other_conversation)).perform
    expect(other.reload).not_to be_opted_out
  end

  it 'aceita a marca da campanha da WhatsApp API (whatsapp_api_campaign_id) numa caixa API' do
    api_inbox = create(:channel_api, account: account).inbox
    api_conversation = create(:conversation, account: account, inbox: api_inbox, contact: contact)
    campaign_message(attributes: { 'whatsapp_api_campaign_id' => 3 }, to: api_conversation)
    model_answers('sim', 'recusa_de_contato')

    described_class.new(incoming('SAIR', to: api_conversation)).perform

    expect(contact.reload.opt_out_source).to eq('campaign_reply')
  end

  it 'reconhece a mensagem da campanha gravada depois, na resposta, com a data do envio (SentMessageRecorder#record_at_reply)' do
    reply = incoming('parem de mandar')
    campaign_message(at: 2.hours.ago)
    model_answers('sim', 'pedido_explicito_de_parar')

    described_class.new(reply).perform

    expect(contact.reload).to be_opted_out
    expect(client).to have_received(:create) do |args|
      expect(JSON.parse(args[:input])['previous_message']).to eq(campaign_text)
    end
  end

  it 'foto sem texto antes do pedido não conta como a primeira resposta' do
    campaign_message
    incoming(nil, at: 5.minutes.ago)
    model_answers('sim', 'pedido_explicito_de_parar')

    described_class.new(incoming('SAIR')).perform

    expect(contact.reload.opt_out_source).to eq('campaign_reply')
  end

  it 'sem vaga no dia, a tentativa seguinte também não chama o modelo' do
    stub_const("#{described_class}::DAILY_LIMIT", 0)
    campaign_message
    reply = incoming('para de mandar')
    model_answers('sim', 'pedido_explicito_de_parar')

    2.times { described_class.new(reply).perform }

    expect(client).not_to have_received(:create)
  end

  describe 'quando o modelo não é chamado' do
    before { model_answers('sim', 'pedido_explicito_de_parar') }

    def expect_untouched(reply)
      described_class.new(reply).perform
      expect(client).not_to have_received(:create)
      expect(contact.reload).not_to be_opted_out
    end

    it 'segunda resposta depois da mesma campanha' do
      campaign_message
      incoming('Quanto custa?', at: 30.minutes.ago)
      expect_untouched(incoming('para de mandar'))
    end

    it 'a última mensagem antes da resposta não é de campanha (alguém da equipe escreveu depois)' do
      campaign_message(at: 2.hours.ago)
      outgoing('Posso ajudar?', at: 1.hour.ago)
      expect_untouched(incoming('para de mandar'))
    end

    it 'conversa sem campanha' do
      outgoing('Bom dia!')
      expect_untouched(incoming('para de mandar'))
    end

    it 'campanha mais antiga que a janela' do
      campaign_message(at: (described_class::WINDOW + 1.hour).ago)
      expect_untouched(incoming('para de mandar'))
    end

    it 'resposta de botão (content_attributes.selected_option): o botão tem o caminho dele, sem IA' do
      campaign_message
      expect_untouched(incoming('Parar avisos', content_attributes: { selected_option: { id: 'stop_notices' } }))
    end

    it 'mensagem sem texto (só mídia)' do
      campaign_message
      expect_untouched(incoming(nil))
    end

    it 'caixa que não é WhatsApp' do
      email_inbox = create(:channel_email, account: account).inbox
      email_conversation = create(:conversation, account: account, inbox: email_inbox, contact: contact)
      campaign_message(to: email_conversation)
      expect_untouched(incoming('para de mandar', to: email_conversation))
    end

    it 'contato que já recusou, por qualquer origem: a origem fica como estava' do
      contact.opt_out!(source: 'manual')
      campaign_message
      described_class.new(incoming('para de mandar')).perform
      expect(client).not_to have_received(:create)
      expect(contact.reload.opt_out_source).to eq('manual')
    end

    it 'teto diário da conta atingido: não chama, não marca e loga o motivo' do
      stub_const("#{described_class}::DAILY_LIMIT", 0)
      campaign_message
      reply = incoming('para de mandar')
      allow(Rails.logger).to receive(:warn)

      expect_untouched(reply)
      expect(Rails.logger).to have_received(:warn).with(
        "[campaign_journey][opt_out_reply] account=#{account.id} conversation=#{conversation.id} message=#{reply.id} limite_diario"
      )
    end
  end

  it 'a decisão fica guardada por mensagem: rodar de novo não paga outra chamada nem conta no teto' do
    campaign_message
    reply = incoming('não quero mais')
    model_answers('nao', 'ambigua')

    2.times { described_class.new(reply).perform }

    expect(client).to have_received(:create).once
    expect(Redis::Alfred.get(described_class.counter_key(account.id)).to_i).to eq(1)
  end

  it 'o custo aparece na Gestão IA, em Campanhas' do
    expect(Crm::Reports::AiUsage.resource_for_feature(described_class::FEATURE)).to eq('Campanhas')
  end

  describe '#applicable?' do
    it 'é verdadeiro só para a primeira resposta a uma campanha recente' do
      campaign_message
      first = incoming('oi', at: 10.minutes.ago)
      second = incoming('tudo bem?')

      expect(described_class.new(first)).to be_applicable
      expect(described_class.new(second)).not_to be_applicable
    end
  end

  # #3637: a ligação que o cliente fez passa pelo opt-out só com o resumo pronto, e é o resumo que vai ao modelo.
  describe 'ligação recebida' do
    let(:waha) { create_whatsapp_api_inbox(account: account) }
    let(:conversa) { create(:conversation, account: account, inbox: waha, contact: contact) }
    let(:resumo_pronto) { { 'estado' => 'pronto', 'quis' => 'Não quer mais receber ofertas', 'combinado' => 'Tirar da lista' } }

    def campanha_waha(at: 1.hour.ago)
      outgoing(campaign_text, attributes: { 'whatsapp_api_campaign_id' => 9 }, at: at, to: conversa)
    end

    def ligacao(resumo: nil, at: 10.minutes.ago, direcao: nil)
      atributos = { 'call_id' => SecureRandom.hex(4), 'outcome' => 'accepted', 'ended' => true, 'at' => at.iso8601,
                    'direcao' => direcao }.compact
      linha = build(:message, account: account, inbox: waha, conversation: conversa, message_type: :activity, content: 'Ligação',
                              content_attributes: { 'waha_call_summary' => atributos }, created_at: at, updated_at: at)
      Waha::RichNative::InternalWrite.mark!(linha).save!
      create(:call, conversation: conversa, message: linha, provider: :waha, direction: direcao == 'saida' ? :outgoing : :incoming,
                    status: 'completed', started_at: at, duration_seconds: 60, meta: resumo ? { 'resumo' => resumo } : {})
      linha
    end

    it 'com o resumo pronto, o modelo recebe o resumo como a resposta e o "sim" marca o contato' do
      campanha_waha
      linha = ligacao(resumo: resumo_pronto)
      model_answers('sim', 'pedido_explicito_de_parar')

      described_class.new(linha).perform

      expect(client).to have_received(:create) do |args|
        expect(JSON.parse(args[:input])).to eq(
          'reply' => 'Ligação do cliente. O cliente quis: "Não quer mais receber ofertas". Ficou combinado: "Tirar da lista".',
          'previous_message' => campaign_text
        )
      end
      expect(contact.reload).to be_opted_out
    end

    it 'sem resumo (ainda fazendo, sem chave, curta demais), a ligação não vai ao modelo' do
      campanha_waha

      expect(described_class.new(ligacao)).not_to be_applicable
      expect(described_class.new(ligacao(resumo: { 'estado' => 'fazendo' }))).not_to be_applicable
    end

    it 'a ligação com resumo é a primeira resposta: o texto depois dela não vai ao modelo' do
      campanha_waha
      ligacao(resumo: resumo_pronto, at: 20.minutes.ago)
      texto = incoming('pode me ligar amanhã?', to: conversa)

      expect(described_class.new(texto)).not_to be_applicable
    end

    it 'o resumo longo vai inteiro: o pedido de parar no fim não se perde' do
      campanha_waha
      longo = { 'estado' => 'pronto', 'quis' => "#{'a' * 590} parar", 'combinado' => "#{'b' * 590} tirar da lista" }
      linha = ligacao(resumo: longo)
      model_answers('sim', 'pedido_explicito_de_parar')

      described_class.new(linha).perform

      expect(client).to have_received(:create) do |args|
        expect(JSON.parse(args[:input])['reply']).to end_with('tirar da lista".')
      end
    end

    it 'o resumo pronto mas vazio não vai ao modelo nem toma a vez do texto' do
      campanha_waha
      vazia = ligacao(resumo: { 'estado' => 'pronto', 'quis' => ' . ', 'combinado' => nil }, at: 20.minutes.ago)

      expect(described_class.new(vazia)).not_to be_applicable
      expect(described_class.new(incoming('SAIR', to: conversa))).to be_applicable
    end

    it 'a ligação sem resumo não conta como primeira resposta: o texto depois dela vai ao modelo' do
      campanha_waha
      ligacao(at: 20.minutes.ago)
      texto = incoming('SAIR', to: conversa)

      expect(described_class.new(texto)).to be_applicable
    end

    it 'a ligação do WhatsApp Oficial (só diz "ligação") não vai ao modelo nem toma a vez do texto' do
      campaign_message
      chamada = conversation.messages.create!(account_id: account.id, inbox_id: inbox.id, message_type: :incoming,
                                              content_type: :voice_call, content: 'Chamada de voz', sender: contact,
                                              created_at: 20.minutes.ago, updated_at: 20.minutes.ago)

      expect(described_class.new(chamada)).not_to be_applicable
      expect(described_class.new(incoming('não quero mais'))).to be_applicable
    end

    describe '.ligacao_resumida' do
      around { |example| with_modified_env(CAMPAIGN_JOURNEY_ENABLED: 'true') { example.run } }

      it 'põe o opt-out na fila para a ligação recebida com resumo' do
        campanha_waha
        linha = ligacao(resumo: resumo_pronto)

        expect { described_class.ligacao_resumida(linha.call) }.to have_enqueued_job(CampaignJourney::OptOutReplyJob).with(linha.id)
      end

      it 'a ligação feita pela equipe não passa pelo opt-out' do
        campanha_waha
        linha = ligacao(resumo: resumo_pronto, direcao: 'saida')

        expect { described_class.ligacao_resumida(linha.call) }.not_to have_enqueued_job(CampaignJourney::OptOutReplyJob)
      end

      it 'o resumo refeito dias depois (fora da janela dos eventos da ligação) não avalia a ligação velha' do
        campanha_waha(at: 3.days.ago)
        linha = ligacao(resumo: resumo_pronto, at: 2.days.ago)
        linha.call.update!(meta: linha.call.meta.merge('ended_at' => 2.days.ago.to_i))

        expect { described_class.ligacao_resumida(linha.call) }.not_to have_enqueued_job(CampaignJourney::OptOutReplyJob)
      end

      # A vez de ir ao modelo é uma por mensagem da campanha: a primeira resposta avaliada fica com ela.
      it 'o texto avaliado antes do resumo ficar pronto fica com a vez: a ligação não vai ao modelo' do
        campanha_waha
        model_answers('nao', 'ambigua')
        linha = ligacao(resumo: { 'estado' => 'fazendo' }, at: 20.minutes.ago)
        texto = incoming('quero saber o preço', at: 10.minutes.ago, to: conversa)
        described_class.new(texto).perform

        linha.call.update!(meta: { 'resumo' => resumo_pronto })
        linha.reload
        expect { described_class.ligacao_resumida(linha.call) }.not_to have_enqueued_job(CampaignJourney::OptOutReplyJob)
        described_class.new(linha).perform

        expect(client).to have_received(:create).once
      end

      it 'o resumo pronto antes do job do texto rodar: a ligação vai ao modelo, uma vez, e o texto não' do
        campanha_waha
        model_answers('sim', 'pedido_explicito_de_parar')
        linha = ligacao(resumo: resumo_pronto, at: 20.minutes.ago)
        texto = incoming('me tira da lista', at: 10.minutes.ago, to: conversa)

        described_class.new(texto).perform
        expect(client).not_to have_received(:create)

        described_class.new(linha).perform
        expect(client).to have_received(:create).once
        expect(contact.reload).to be_opted_out
      end

      it 'o texto que falhou no provedor não segura a vez: a ligação anterior, resumida antes da nova tentativa, vai ao modelo' do
        campanha_waha
        linha = ligacao(resumo: { 'estado' => 'fazendo' }, at: 20.minutes.ago)
        texto = incoming('me tira da lista', at: 10.minutes.ago, to: conversa)
        allow(client).to receive(:create).and_raise(Crm::Ai::ResponsesClient::Error, 'fora')
        expect { described_class.new(texto).perform }.to raise_error(Crm::Ai::ResponsesClient::Error)

        linha.call.update!(meta: { 'resumo' => resumo_pronto })
        linha.reload
        model_answers('sim', 'pedido_explicito_de_parar')
        expect { described_class.ligacao_resumida(linha.call) }.to have_enqueued_job(CampaignJourney::OptOutReplyJob).with(linha.id)
        described_class.new(linha).perform
        expect(contact.reload).to be_opted_out

        # A nova tentativa do texto: já há resposta antes dele, e ele não vai ao modelo.
        described_class.new(texto).perform
        expect(client).to have_received(:create).twice
      end

      # O MockRedis dos testes não aborta o EXEC: a disputa é simulada pela primeira tentativa, que volta nil depois que o
      # texto mais novo gravou a vez entre a leitura e a gravação.
      it 'a vez gravada por outra resposta no meio da troca: lê de novo e a ligação mais antiga fica com ela' do
        campanha_waha
        linha = ligacao(resumo: resumo_pronto, at: 20.minutes.ago)
        texto = incoming('me tira da lista', at: 10.minutes.ago, to: conversa)
        model_answers('sim', 'pedido_explicito_de_parar')
        avaliacao = described_class.new(linha)
        disputou = false
        allow(avaliacao).to receive(:tentar_tomar_a_vez).and_wrap_original do |original|
          next original.call if disputou

          disputou = true
          Redis::Alfred.set(avaliacao.send(:vez_key), texto.id.to_s)
          nil
        end

        avaliacao.perform

        expect(client).to have_received(:create).once
        expect(contact.reload).to be_opted_out
      end

      it 'de duas ligações resumidas, só uma vai ao modelo, a que ficou pronta e foi avaliada primeiro' do
        campanha_waha
        model_answers('nao', 'ambigua')
        primeira = ligacao(resumo: { 'estado' => 'fazendo' }, at: 30.minutes.ago)
        segunda = ligacao(resumo: resumo_pronto, at: 15.minutes.ago)
        described_class.new(segunda).perform

        primeira.call.update!(meta: { 'resumo' => resumo_pronto })
        primeira.reload
        expect(described_class.new(primeira)).not_to be_applicable
        described_class.new(primeira).perform

        expect(client).to have_received(:create).once
      end
    end
  end
end
