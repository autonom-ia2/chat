require 'rails_helper'

# #3637, item 4 — a ligação do WhatsApp entra na transcrição por e-mail e no LeadSquared (a mesma lista de mensagens):
# quem atendeu, a duração, o que o cliente quis e o combinado; sem resumo, as últimas falas. Conversa sem ligação: a
# lista e o e-mail ficam como eram.
RSpec.describe Waha::Ligacoes::Leitura do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:inbox) do
    create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true }).inbox
  end
  let(:contact) { create(:contact, account: account, name: 'Carla') }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact) }
  let(:marina) { create(:user, account: account, role: :agent, name: 'Marina') }
  let(:inicio) { Time.zone.parse('2026-12-09 13:00:00 UTC') }

  def mensagem(texto, minuto:, tipo: :incoming)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: tipo, content: texto,
                     sender: tipo == :incoming ? contact : marina, created_at: inicio + minuto.minutes)
  end

  # Como o conector cria a linha da ligação: escrita interna (sem a marca, o ContractGuard tira o resumo).
  def linha(texto, minuto:, resumo: {}, escondida: false)
    atributos = { 'waha_call_summary' => { 'call_id' => "C#{minuto}", 'outcome' => 'accepted', 'is_video' => false }.merge(resumo) }
    atributos[Waha::RichNative::Inbound::HIDDEN_KEY] = true if escondida
    nova = build(:message, account: account, inbox: inbox, conversation: conversation, message_type: :activity, content: texto,
                           content_attributes: atributos, created_at: inicio + minuto.minutes)
    Waha::RichNative::InternalWrite.mark!(nova).save!
    nova
  end

  def ligacao(linha, **atributos)
    create(:call, { account: account, inbox: inbox, conversation: conversation, contact: contact, provider: :waha, message: linha,
                    provider_call_id: linha.content_attributes['waha_call_summary']['call_id'], direction: :incoming,
                    status: 'completed', accepted_by_agent: marina, started_at: linha.created_at }.merge(atributos))
  end

  def pronto(quis, combinado)
    { 'resumo' => { 'estado' => 'pronto', 'quis' => quis, 'combinado' => combinado } }
  end

  def falas(*textos)
    lista = textos.each_with_index.map do |texto, indice|
      { 't' => indice, 'lado' => indice.even? ? 'cliente' : 'atendente', 'texto' => texto }
    end
    { 'falas' => lista }
  end

  def da_transcricao
    conversation.messages.chat.select(&:conversation_transcriptable?)
  end

  describe '.mensagens_com_ligacoes' do
    it 'conversa sem ligação: a mesma lista, sem nenhuma atividade do sistema' do
      oi = mensagem('Oi', minuto: 0)
      mensagem('Conversa atribuída', minuto: 1, tipo: :activity)
      lista = da_transcricao

      expect(described_class.mensagens_com_ligacoes(conversation, lista)).to equal(lista)
      expect(lista).to eq([oi])
    end

    it 'a ligação entra na ordem do tempo; a linha escondida e as outras atividades, não' do
      oi = mensagem('Oi', minuto: 0)
      atendida = linha('Ligação atendida por Marina', minuto: 5)
      linha('Ligação registrada', minuto: 6, escondida: true)
      mensagem('Conversa atribuída', minuto: 7, tipo: :activity)
      depois = mensagem('Obrigada!', minuto: 10, tipo: :outgoing)

      expect(described_class.mensagens_com_ligacoes(conversation, da_transcricao)).to eq([oi, atendida, depois])
    end
  end

  describe 'a ligação da API oficial (#3759)' do
    def cartao(minuto:, status: 'completed')
      linha = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                               content: 'WhatsApp Call', content_type: :voice_call, sender: contact, created_at: inicio + minuto.minutes)
      create(:call, account: account, inbox: inbox, conversation: conversation, contact: contact, provider: :whatsapp, message: linha,
                    direction: :incoming, status: status, accepted_by_agent: marina, started_at: linha.created_at,
                    duration_seconds: 185, meta: pronto('Cotar o seguro', 'Enviar a proposta'))
      linha
    end

    it 'o cartão sai como fala do cliente e entra como ligação; o que ainda toca, não entra' do
      oi = mensagem('Oi', minuto: 0)
      atendida = cartao(minuto: 5)
      cartao(minuto: 8, status: 'ringing')

      lista = described_class.mensagens_com_ligacoes(conversation, da_transcricao)

      expect(lista).to eq([oi, atendida])
      expect(described_class.linhas_de_texto(atendida).first).not_to include('WhatsApp Call')
      expect(described_class.linhas_de_texto(atendida).join("\n")).to include('Cotar o seguro')
    end
  end

  describe '.linhas_de_texto' do
    it 'com resumo: quem atendeu, a duração, o que o cliente quis e o combinado' do
      atendida = linha('Ligação atendida por Marina', minuto: 0, resumo: { 'duracao' => 185 })
      ligacao(atendida, meta: pronto('Cotar seguro auto.', 'Enviar a proposta amanhã.').merge(falas('não deve aparecer')))

      expect(described_class.linhas_de_texto(atendida.reload)).to eq([
                                                                       'Ligação atendida por Marina · 3 min',
                                                                       'O cliente quis: Cotar seguro auto.',
                                                                       'Ficou combinado: Enviar a proposta amanhã.'
                                                                     ])
    end

    it 'a ligação feita pela equipe: o motivo de ter ligado, no lugar do que o cliente quis (#3748)' do
      feita = linha('Ligação feita por Marina', minuto: 0, resumo: { 'duracao' => 65 })
      ligacao(feita, direction: :outgoing, meta: { 'resumo' => pronto('Confirmar o horário da visita.', '')['resumo'].merge('motivo' => true) })

      expect(described_class.linhas_de_texto(feita.reload)).to eq([
                                                                    'Ligação feita por Marina · 1 min',
                                                                    'Motivo da ligação: Confirmar o horário da visita.'
                                                                  ])
    end

    it 'sem resumo: as últimas falas, das mais antigas para as mais novas, só as últimas' do
      atendida = linha('Ligação atendida por Marina', minuto: 0)
      ligacao(atendida, duration_seconds: 40, meta: falas('primeira', 'a', 'b', 'c', 'd', 'e', 'Quero cotar', 'Mando amanhã'))

      expect(described_class.linhas_de_texto(atendida.reload)).to eq(
        ['Ligação atendida por Marina · menos de 1 min', 'Últimas falas da ligação:', 'Cliente: b', 'Atendente: c',
         'Cliente: d', 'Atendente: e', 'Cliente: Quero cotar', 'Atendente: Mando amanhã']
      )
    end

    it 'a fala longa demais é cortada pelo começo: o fim da ligação é o combinado' do
      atendida = linha('Ligação atendida por Marina', minuto: 0)
      ligacao(atendida, meta: falas("#{'x' * 700} fim"))

      fala = described_class.dados(atendida.reload)[:ultimas_falas].sole

      expect(fala[:texto]).to start_with('…').and end_with(' fim')
      expect(fala[:texto].length).to eq(described_class::MAX_CARACTERES_DAS_FALAS + 1)
    end

    it 'a ligação que ninguém atendeu, ou sem o registro guardado: só a linha, nunca texto vazio' do
      perdida = linha('Ligação de voz perdida', minuto: 0)

      expect(described_class.linhas_de_texto(perdida)).to eq(['Ligação de voz perdida'])
    end
  end

  describe 'na transcrição por e-mail' do
    let(:mailer) { ConversationReplyMailer.new }

    before do
      allow(ConversationReplyMailer).to receive(:new).and_return(mailer)
      allow(mailer).to receive(:smtp_config_set_or_development?).and_return(true)
    end

    # Só monta o e-mail (fora de spec/mailers a entrega iria ao sendmail).
    def email
      ConversationReplyMailer.conversation_transcript(conversation, 'cliente@example.com').message.decoded
    end

    it 'traz a ligação com o resumo, entre as mensagens' do
      mensagem('Oi, quero um seguro', minuto: 0)
      atendida = linha('Ligação atendida por Marina', minuto: 5, resumo: { 'duracao' => 180 })
      ligacao(atendida, meta: pronto('Cotar seguro auto', 'Enviar a proposta amanhã'))

      corpo = email

      expect(corpo).to include('Oi, quero um seguro', 'Ligação atendida por Marina · 3 min', 'O cliente quis: Cotar seguro auto',
                               'Ficou combinado: Enviar a proposta amanhã')
      expect(corpo.index('Oi, quero um seguro')).to be < corpo.index('Ligação atendida por Marina')
    end

    it 'conversa sem ligação: nenhum texto de ligação' do
      mensagem('Oi, quero um seguro', minuto: 0)

      expect(email).to include('Oi, quero um seguro')
      expect(email).not_to include('Ligação', 'Últimas falas')
    end
  end

  describe 'no LeadSquared' do
    let(:hook) do
      create(:integrations_hook, :leadsquared, account: account, settings: {
               'access_key' => 'chave', 'secret_key' => 'segredo', 'endpoint_url' => 'https://api.leadsquared.com/v2', 'timezone' => 'UTC'
             })
    end

    before do
      account.enable_features('crm_integration')
      allow(GlobalConfig).to receive(:get).and_return({})
      allow(GlobalConfig).to receive(:get).with('BRAND_NAME').and_return({ 'BRAND_NAME' => 'Marca' })
    end

    it 'a nota da transcrição traz a ligação com o resumo' do
      mensagem('Oi', minuto: 0)
      atendida = linha('Ligação atendida por Marina', minuto: 5, resumo: { 'duracao' => 180 })
      ligacao(atendida, meta: pronto('Cotar seguro auto', 'Enviar a proposta amanhã'))

      nota = Crm::Leadsquared::Mappers::ConversationMapper.map_transcript_activity(hook, conversation)

      expect(nota).to include("[2026-12-09 13:05] Ligação atendida por Marina · 3 min\nO cliente quis: Cotar seguro auto\n" \
                              'Ficou combinado: Enviar a proposta amanhã')
      expect(nota).to include('Oi')
    end
  end
end
