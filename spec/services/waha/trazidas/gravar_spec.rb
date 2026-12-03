require 'rails_helper'

# #3326 — a mensagem trazida entra em silêncio: nada vai ao cliente, e nada avisa, aciona ou atribui ninguém. Um caso por efeito.
RSpec.describe Waha::Trazidas::Gravar, :aggregate_failures do
  include ActiveJob::TestHelper
  include_context 'with caixa que voltou'

  let(:trazida) { trazida_em_andamento }
  let(:ontem) { agora - 1.day }
  let(:eventos) { [] }

  def ouvir_os_eventos
    allow(Rails.configuration.dispatcher).to receive(:dispatch) { |nome, *| eventos << nome }
  end

  def duas_mensagens
    [gravar(trazida, do_historico('M1', hora: ontem, texto: 'Oi')),
     gravar(trazida, do_historico('M2', hora: ontem + 1.minute, texto: 'Olá', nossa: true))].map(&:mensagem)
  end

  # Tudo o que responde sozinho, ligado.
  def ligar_tudo_na_caixa
    caixa.update!(greeting_enabled: true, greeting_message: 'Bem-vindo!', csat_survey_enabled: true, enable_auto_assignment: true,
                  working_hours_enabled: true, out_of_office_message: 'Estamos fechados')
    caixa.working_hours.find_each { |dia| dia.update!(closed_all_day: true) }
    create(:agent_bot_inbox, inbox: caixa, agent_bot: create(:agent_bot, account: account))
    atendente = create(:user, account: account, role: :agent)
    create(:inbox_member, inbox: caixa, user: atendente)
    allow(OnlineStatusTracker).to receive(:get_available_users).and_return(atendente.id.to_s => 'online')
  end

  describe 'quem nunca falou aqui, com tudo ligado' do
    it 'entram só as importadas: nenhum trabalho na fila, nenhum evento, ninguém atribuído' do
      ligar_tudo_na_caixa
      trazida
      ouvir_os_eventos

      expect { duas_mensagens }.not_to have_enqueued_job

      expect(eventos).to be_empty
      expect(Message.where(inbox_id: caixa.id).pluck(:content)).to contain_exactly('Oi', 'Olá')
      expect(caixa.conversations.sole).to have_attributes(status: 'resolved', assignee_id: nil, assignee_agent_bot_id: nil, waiting_since: nil,
                                                          created_at: ontem, last_activity_at: ontem)
      expect(Notification.count).to eq(0)
    end

    it 'o contato nasce com o nome, o telefone e os códigos do WhatsApp, marcado como desta importação' do
      duas_mensagens

      expect(caixa.contacts.sole).to have_attributes(name: 'Cliente Exemplo', phone_number: '+5511900000010')
      expect(caixa.contacts.sole.custom_attributes).to include('waha_whatsapp_chat_id' => chat)
      expect(caixa.contacts.sole.additional_attributes).to include('trazida_id' => trazida.id)
    end

    it 'caixa com robô que não é webhook: a conversa não fica esperando por ele' do
      create(:integrations_hook, :dialogflow, account: account, inbox: caixa)
      expect(caixa.reload).to be_active_bot

      duas_mensagens

      expect(caixa.conversations.sole).to have_attributes(status: 'resolved', assignee_agent_bot_id: nil)
    end

    it 'caixa com o CRM ligado: não cria card' do
      funil, etapa = create_crm_pipeline(account: account, user: dono)
      Crm::InboxSetting.create!(account: account, inbox: caixa, crm_enabled: true, default_pipeline: funil, default_stage: etapa)

      perform_enqueued_jobs { duas_mensagens }

      expect(account.crm_cards.count).to eq(0)
    end
  end

  describe 'quem já tem conversa nesta caixa' do
    let(:contato) { contato_da_caixa }
    let(:atendente) { create(:user, account: account, role: :agent) }
    let!(:conversa) { conversa_da_caixa(contato, status: :open, assignee: atendente) }

    before { ao_vivo(conversa, :incoming, hora: agora - 5.minutes) }

    it 'entram na última conversa dele, sem mexer na conversa nem no contato' do
      antes = [conversa.reload.attributes, contato.reload.attributes]
      ouvir_os_eventos

      expect { duas_mensagens }.not_to have_enqueued_job

      expect(eventos).to be_empty
      expect(conversa.messages.importadas(trazida.id).count).to eq(2)
      expect([conversa.reload.attributes, contato.reload.attributes]).to eq(antes)
      expect(caixa.conversations.count).to eq(1)
    end

    it 'a nossa fica sem autor, mesmo com a conversa atribuída a alguém' do
      nossa = duas_mensagens.last

      expect(nossa).to have_attributes(sender: nil, message_type: 'outgoing', status: 'read')
      expect(nossa.content_attributes).to include('external_echo' => true)
      expect(nossa.content_attributes).not_to have_key(Waha::EcoDoCelular::CHAVE)
    end

    it 'acha a pessoa pelo código interno do WhatsApp, e entre duas fichas prefere a que tem telefone' do
      contato.update!(custom_attributes: { 'waha_whatsapp_lid' => '99887766554433@lid' })
      create(:contact_inbox, inbox: caixa, contact: create(:contact, account: account, phone_number: nil,
                                                                     custom_attributes: { 'waha_whatsapp_chat_id' => chat }))
      mensagem = do_historico('C1', hora: ontem, contact: { chat_id: chat, lid: '99887766554433@LID' })

      expect(gravar(trazida, mensagem).mensagem.conversation.contact).to eq(contato)
    end

    it 'só procura nesta caixa: o mesmo telefone em outra caixa não leva a mensagem para lá' do
      outra = caixa_do_motor(account, dono, sessao: '5511900000002').inbox
      de_la = conversa_da_caixa(contato_da_caixa(outra, quem: '5511900000088@c.us'), inbox: outra)

      criada = gravar(trazida, do_historico('C2', hora: ontem, quem: '5511900000088@c.us')).mensagem

      expect(criada.inbox).to eq(caixa)
      expect(de_la.messages.count).to eq(0)
    end
  end

  it 'o texto entra ao pé da letra, e não com os dados de hoje' do
    texto = 'Use {{contact.name}} e {{ agent.name }}'
    expect(gravar(trazida, do_historico('L1', hora: ontem, texto: texto, nossa: true)).mensagem.reload.content).to eq(texto)
  end

  it 'o arquivo que não subiu na primeira vez sobe quando o conector repete a mensagem' do
    foto = -> { Rack::Test::UploadedFile.new(Rails.root.join('spec/assets/avatar.png'), 'image/png') }
    blob = gravar(trazida, do_historico('F1', hora: ontem, texto: nil), arquivos: [foto.call]).mensagem.attachments.sole.file.blob
    blob.service.delete(blob.key)

    expect(gravar(trazida, do_historico('F1', hora: ontem, texto: nil), arquivos: [foto.call]).nome).to eq('ja_existia')

    expect(blob.service.exist?(blob.key)).to be(true)
    expect(trazida.reload).to have_attributes(trazidas: 1, ja_existiam: 1)
  end

  it 'o arquivo grande demais não sobe: a mensagem entra com o aviso, ou com a legenda' do
    stub_const('Waha::Trazidas::Pacote::MAIOR_ARQUIVO', 1.kilobyte)
    foto = -> { [Rack::Test::UploadedFile.new(Rails.root.join('spec/assets/avatar.png'), 'image/png')] }

    mensagens = [nil, 'A foto do carro'].map.with_index do |legenda, i|
      gravar(trazida, do_historico("B#{i}", hora: ontem, texto: legenda), arquivos: foto.call).mensagem
    end

    expect(mensagens.map(&:content)).to eq([Waha::RichNative::Inbound::MediaFailed.notice(account, 'image'), 'A foto do carro'])
    expect(mensagens.flat_map(&:attachments)).to be_empty
    expect(trazida.reload).to have_attributes(trazidas: 2, sem_arquivo: 2, falharam: 0)
  end

  it 'reação, edição, voto e ligação do histórico não mexem em outra mensagem' do
    original = gravar(trazida, do_historico('X1', hora: ontem)).mensagem
    antes = original.reload.attributes
    extras = { 'waha_reaction' => { 'emoji' => '👍', 'target_id' => original.id }, 'waha_edit' => { 'target_id' => original.id, 'text' => 'Outro' },
               'in_reply_to' => original.id, 'crm_follow_up_id' => 1 }

    criada = gravar(trazida, do_historico('X2', hora: ontem + 1.minute, content_attributes: extras)).mensagem

    expect(criada.content_attributes.keys).to contain_exactly('history_import')
    expect(original.reload.attributes).to eq(antes)
  end

  it 'a localização entra pelo mesmo tratamento da que chega ao vivo' do
    account.enable_features!(Waha::RichNative::FLAG)
    extras = { 'waha_location' => { 'latitude' => -23.5, 'longitude' => -46.6, 'name' => 'Praça' } }

    criada = gravar(trazida, do_historico('X3', hora: ontem, texto: nil, content_attributes: extras)).mensagem

    expect(criada.attachments.map(&:file_type)).to eq(['location'])
  end

  it 'a mensagem que o banco não aceita conta como falta, e a próxima entra' do
    longa = do_historico('I1', hora: ontem, texto: 'a' * 160_000)

    expect(gravar(trazida, longa)).to have_attributes(nome: 'recusada', motivo: 'invalida')
    expect(caixa.conversations).to be_empty
    expect(gravar(trazida, do_historico('I2', hora: ontem))).to have_attributes(nome: 'criada')
    expect(trazida.reload).to have_attributes(trazidas: 1, falharam: 1)
  end

  it 'depois que a importação terminou, não grava nada' do
    trazida.update!(situacao: :pronta)
    expect { gravar(trazida, do_historico('Z1', hora: ontem)) }.to raise_error(described_class::Encerrada)
    expect(Message.where(inbox_id: caixa.id)).to be_empty
  end
end
