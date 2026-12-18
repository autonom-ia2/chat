require 'rails_helper'

# #3306: "só para quem segue", do primeiro privado à entrega, com a Meta simulada só na borda (Instagram::CommentsClient).
RSpec.describe Crm::MetaAds::ComentariosIa::Toque do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:channel) { create(:channel_instagram, account: account) }
  let(:inbox) { channel.inbox }
  let(:care) do
    create(:crm_meta_ads_comment_care, :so_quem_segue, account: account, target_id: '1790', message: 'Aqui está o guia!',
                                                       button: { 'title' => 'Abrir o guia', 'url' => 'https://loja.com/guia' })
  end
  let(:cliente) { instance_double(Instagram::CommentsClient) }
  let(:resposta) { Instagram::CommentsClient::Result }
  let(:enviadas) { [] }
  let(:entrega) { instance_double(Crm::Entrega, call: nil) }
  let(:path) { Crm::MetaAdsCommentPath.sole }
  let(:conversation) { path.conversation }

  def aceita(mid = "mid-#{enviadas.size}")
    resposta.new(ok: true, http_code: 200, data: { 'message_id' => mid, 'recipient_id' => 'igsid-1' })
  end

  def recusa(codigo = 100, http: 400)
    resposta.new(ok: false, http_code: http, data: nil, error_code: codigo)
  end

  def segue(valor)
    dados = valor.nil? ? { 'id' => 'igsid-1' } : { 'is_user_follow_business' => valor }
    allow(cliente).to receive(:follows_business).with('igsid-1').and_return(resposta.new(ok: true, http_code: 200, data: dados))
  end

  # O primeiro privado, pelo motor.
  def abrir
    comentario = Crm::MetaAds::ComentariosIa::Comentario.new(
      network: 'instagram', account_id: account.id, inbox_id: inbox.id, post_id: '1790', comment_id: 'c-1', from_id: 'ig-1',
      from_name: 'carla', text: 'Quero o guia', created_time: 1.minute.ago
    )
    Crm::MetaAds::ComentariosIa::Rede::Instagram.new(inbox, comentario).privado(care)
  end

  def tocar(botao = 'opening_button', mid: SecureRandom.uuid, sender: 'igsid-1')
    messaging = { sender: { id: sender }, postback: { mid: mid, title: 'x', payload: path.payload(botao) } }.with_indifferent_access
    perform_enqueued_jobs(only: Crm::MetaAds::ComentariosIa::ToqueJob) { described_class.receber!(messaging, channel) }
  end

  def textos
    enviadas.map { |mensagem| mensagem[:text] || mensagem.dig(:attachment, :payload, :text) || mensagem.dig(:attachment, :type) }
  end

  def na_conversa(tipo)
    conversation.messages.where(message_type: tipo).order(:id).pluck(:content)
  end

  before do
    account.enable_features!(Crm::MetaAds::ComentariosIa::Cuidar::FLAG)
    allow(Crm::Entrega).to receive(:new).and_return(entrega)
    allow(Instagram::CommentsClient).to receive(:new).and_return(cliente)
    allow(cliente).to receive(:private_reply) { |_id, mensagem| enviadas.push(mensagem.is_a?(Hash) ? mensagem : { text: mensagem }) && aceita }
    allow(cliente).to receive(:send_message) { |_id, mensagem| enviadas.push(mensagem) && aceita }
  end

  it 'o primeiro privado leva só o botão do caminho, assinado, e fica na conversa', :aggregate_failures do
    expect(abrir.ok).to be(true)

    botao = enviadas.sole.dig(:attachment, :payload, :buttons).sole
    expect(botao).to include(type: 'postback', title: 'Quero receber')
    expect(Crm::MetaAdsCommentPath.do_payload(botao[:payload])).to eq([path, 'opening_button'])
    expect(path).to have_attributes(person_id: 'igsid-1', asked_at: be_present, without_button: false)
    expect(na_conversa(:outgoing)).to eq(["Oi! Quer receber?\n\n[Quero receber]"])
  end

  it 'quem já segue recebe no primeiro toque, e o toque não vira mensagem recebida', :aggregate_failures do
    abrir
    segue(true)

    expect(tocar).to be(true)

    expect(textos.last).to eq('Aqui está o guia!')
    expect(enviadas.last.dig(:attachment, :payload, :buttons)).to eq([{ type: 'web_url', title: 'Abrir o guia', url: 'https://loja.com/guia' }])
    expect(path.reload).to have_attributes(received_at: be_present, followed_at: nil, working_at: nil)
    expect(conversation.messages.incoming).to be_empty
    expect(na_conversa(:activity)).to include('Tocou no botão “Quero receber”')
    expect(conversation.messages.outgoing.map { |mensagem| Messages::EnvioAutomatico.automatico?(mensagem) }).to all(be(true))
  end

  it 'não segue, toca sem seguir, segue e recebe uma vez só', :aggregate_failures do
    abrir
    segue(false)
    tocar
    tocar('ask_button')
    tocar('ask_button')
    segue(true)
    tocar('ask_button')
    tocar('ask_button')

    expect(textos).to eq(['Oi! Quer receber?', 'Falta só um passo: siga o nosso perfil.', 'Ainda não vi você entre os seguidores.',
                          'Ainda não vi você entre os seguidores.', 'Aqui está o guia!'])
    expect(Crm::MetaAdsCommentPath.numeros(care.id)).to eq(asked: 1, tapped: 1, received: 1, new_followers: 1)
  end

  it 'o webhook repetido e o segundo toque enquanto o primeiro é atendido não entregam de novo', :aggregate_failures do
    abrir
    segue(false)
    2.times { tocar(mid: 'toque-1') }
    path.update!(working_at: 10.seconds.ago)
    tocar(mid: 'toque-2')

    expect(textos.size).to eq(2)
    expect(na_conversa(:activity).size).to eq(2)

    path.update!(working_at: 3.minutes.ago)
    tocar(mid: 'toque-3')
    expect(textos.last).to eq('Ainda não vi você entre os seguidores.')
  end

  it 'o toque libera a resposta da equipe, mesmo quando nada foi entregue', :aggregate_failures do
    abrir
    expect(conversation.can_reply?).to be(false)
    allow(cliente).to receive(:follows_business).and_raise(ArgumentError)

    tocar

    expect(na_conversa(:activity)).to include('Não consegui entregar a mensagem. Mande você, se quiser.')
    expect(Conversation.find(conversation.id).can_reply?).to be(true)
    expect(conversation.messages.activity.order(:id).first.content_attributes).to include('opens_reply_window' => true)
  end

  it 'sem conversa aberta para o caminho, o toque cria uma e é atendido nela', :aggregate_failures do
    abrir
    path.conversation.update!(status: :resolved)
    path.update!(conversation: nil)
    segue(true)

    expect { tocar }.to change(Conversation, :count).by(1)

    expect(textos.last).to eq('Aqui está o guia!')
    nova = path.reload.conversation
    expect(nova.messages.activity.pluck(:content)).to include('Tocou no botão “Quero receber”')
    expect(Conversations::MessageWindowService.new(nova).can_reply?).to be(true)
  end

  # O Sidekiq devolve à fila o job que o desligamento interrompeu, com o mesmo id.
  describe 'o processo cai no meio do toque' do
    let(:job) { Crm::MetaAds::ComentariosIa::ToqueJob.new(path.id, 'opening_button', 'toque-1') }

    before { abrir }

    def cair
      expect { job.perform_now }.to raise_error(Sidekiq::Shutdown)
    end

    it 'antes de mandar: o mesmo job termina, com o toque anotado uma vez só; repetido depois, não faz nada', :aggregate_failures do
      allow(cliente).to receive(:follows_business).and_raise(Sidekiq::Shutdown)
      cair
      segue(false)
      tocar(mid: 'toque-1')
      expect(textos.size).to eq(1)

      2.times { job.perform_now }

      expect(textos).to eq(['Oi! Quer receber?', 'Falta só um passo: siga o nosso perfil.'])
      expect(na_conversa(:activity).size).to eq(1)
      expect(path.reload).to have_attributes(working_at: nil, not_following_at: be_present, reminded_at: nil)
    end

    it 'durante a chamada à Meta: a mensagem pode ter saído, nada vai de novo e a equipe recebe; um novo toque entrega', :aggregate_failures do
      segue(true)
      allow(cliente).to receive(:send_message).and_raise(Sidekiq::Shutdown)
      cair
      allow(cliente).to receive(:send_message) { |_id, mensagem| enviadas.push(mensagem) && aceita }

      2.times { job.perform_now }
      expect(textos.size).to eq(1)
      expect(entrega).to have_received(:call).once

      tocar
      expect(textos.last).to eq('Aqui está o guia!')
    end

    it 'depois de a Meta aceitar o arquivo: só a mensagem sai, sem repetir o arquivo', :aggregate_failures do
      segue(true)
      care.file.attach(io: StringIO.new('foto'), filename: 'guia.png', content_type: 'image/png')
      care.file.blob.update!(content_type: 'image/png')
      allow(Crm::MetaAds::ComentariosIa::Mensagem).to receive(:com_botoes).and_raise(Sidekiq::Shutdown)
      cair
      allow(Crm::MetaAds::ComentariosIa::Mensagem).to receive(:com_botoes).and_call_original

      job.perform_now

      expect(textos).to eq(['Oi! Quer receber?', 'image', 'Aqui está o guia!'])
    end
  end

  it 'a Meta fora do ar: diz que não deu para conferir, com o botão, e nunca que a pessoa não segue', :aggregate_failures do
    abrir
    allow(cliente).to receive(:follows_business).and_return(recusa(nil, http: nil), recusa(1, http: 500), recusa(4))
    3.times { tocar }

    expect(textos.drop(1).uniq).to eq([I18n.t('conversations.messages.meta_ads_comment.unknown', locale: :pt_BR)])
    expect(enviadas.last.dig(:attachment, :payload, :buttons).sole).to include(title: 'Já sigo')
    expect(path.reload).to have_attributes(not_following_at: nil, received_at: nil)
  end

  it 'a Meta respondeu sem dizer se a pessoa segue: ela recebe', :aggregate_failures do
    abrir
    segue(nil)
    tocar

    expect(textos.last).to eq('Aqui está o guia!')
    expect(path.reload.followed_at).to be_nil
  end

  describe 'o arquivo' do
    before { segue(true) }

    def com_arquivo(nome, tipo)
      care.file.attach(io: StringIO.new('conteudo'), filename: nome, content_type: tipo)
      care.file.blob.update!(content_type: tipo)
      abrir
      tocar
    end

    it 'foto vai dentro da conversa, antes da mensagem, e a equipe a vê no histórico', :aggregate_failures do
      com_arquivo('guia.png', 'image/png')

      expect(textos).to eq(['Oi! Quer receber?', 'image', 'Aqui está o guia!'])
      expect(conversation.messages.outgoing.joins(:attachments).sole.attachments.sole.file.blob).to eq(care.file.blob)
    end

    it 'PDF vai num botão na mesma mensagem do texto, nunca como anexo (#3480)', :aggregate_failures do
      com_arquivo('guia.pdf', 'application/pdf')

      expect(textos).to eq(['Oi! Quer receber?', 'Aqui está o guia!'])
      expect(enviadas.last.dig(:attachment, :payload, :buttons).first).to include(type: 'web_url', title: 'Baixar o arquivo')
      expect(conversation.messages.outgoing.joins(:attachments)).to be_empty
    end

    it 'outro tipo, e o que a Meta recusar, vão num botão que abre o arquivo', :aggregate_failures do
      com_arquivo('tabela.xlsx', 'application/vnd.ms-excel')
      expect(textos).to eq(['Oi! Quer receber?', 'Aqui está o guia!'])
      expect(enviadas.last.dig(:attachment, :payload, :buttons).first).to include(title: 'Baixar o arquivo')
    end

    it 'a mensagem que faltou sai no próximo toque, sem repetir o arquivo', :aggregate_failures do
      respostas = [aceita('a'), recusa(1, http: 500), aceita('b')]
      allow(cliente).to receive(:send_message) { |_id, mensagem| enviadas.push(mensagem) && respostas.shift }

      com_arquivo('guia.png', 'image/png')
      expect(path.reload).to have_attributes(file_sent_at: be_present, received_at: nil, failed_at: be_present)
      expect(conversation.reload.status).to eq('open')
      expect(na_conversa(:activity)).to include('Não consegui entregar a mensagem. Mande você, se quiser.')
      tocar

      expect(textos).to eq(['Oi! Quer receber?', 'image', 'Aqui está o guia!', 'Aqui está o guia!'])
      expect(path.reload.received_at).to be_present
      expect(entrega).to have_received(:call).once
    end
  end

  it 'o primeiro privado recusado não deixa caminho; sem resposta da Meta, o botão dele continua valendo', :aggregate_failures do
    allow(cliente).to receive(:private_reply).and_return(recusa(190))
    expect(abrir.ok).to be(false)
    expect(Crm::MetaAdsCommentPath.count).to eq(0)

    allow(cliente).to receive(:private_reply).and_return(recusa(nil, http: nil))
    expect(abrir).to have_attributes(ok: false, talvez_entregue: true)
    segue(true)
    tocar
    expect(path.reload).to have_attributes(person_id: 'igsid-1', received_at: be_present)
  end

  describe 'de quem é o toque' do
    before do
      abrir
      segue(true)
    end

    it 'payload de fora, de outra pessoa ou de cuidado pausado segue como mensagem comum', :aggregate_failures do
      de_fora = { sender: { id: 'igsid-1' }, postback: { mid: 'm', payload: 'BUY_ITEM_123' } }.with_indifferent_access
      expect(described_class.receber!(de_fora, channel)).to be(false)
      expect(tocar(sender: 'outra-pessoa')).to be(false)
      care.update!(status: 'paused')
      expect(tocar).to be(false)
      expect(enviadas.size).to eq(1)
    end

    it 'no mesmo Instagram em outra conta, o botão não vira nada' do
      outro = create(:channel_instagram, account: create(:account), instagram_id: channel.instagram_id)
      messaging = { sender: { id: 'igsid-1' }, postback: { mid: 'm', payload: path.payload('opening_button') } }.with_indifferent_access

      expect { expect(described_class.receber!(messaging, outro)).to be(true) }
        .not_to have_enqueued_job(Crm::MetaAds::ComentariosIa::ToqueJob)
    end
  end

  describe 'sem botão (a Meta não o aceitou)' do
    before do
      allow(cliente).to receive(:private_reply) do |_id, mensagem|
        next recusa if mensagem.is_a?(Hash)

        enviadas.push({ text: mensagem }) && aceita
      end
      allow(cliente).to receive(:send_message) do |_id, mensagem|
        next recusa if mensagem.dig(:attachment, :payload, :buttons)&.first&.fetch(:type) == 'postback'

        enviadas.push(mensagem) && aceita
      end
      abrir
    end

    def responder(texto)
      mensagem = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: texto)
      perform_enqueued_jobs(only: Crm::MetaAds::ComentariosIa::ToqueJob) { described_class.resposta!(mensagem) }
    end

    it 'pede que a pessoa responda, e qualquer resposta vale como o toque', :aggregate_failures do
      expect(textos.sole).to eq("Oi! Quer receber?\n\nPara receber, é só responder esta mensagem.")
      segue(false)
      responder('👍')
      expect(textos.last).to include('Falta só um passo', 'é só me responder aqui')
      segue(true)
      responder('qualquer coisa')

      expect(textos.last).to eq('Aqui está o guia!')
      responder('obrigada')
      expect(textos.size).to eq(3)
    end

    it 'quem já ouviu que não apareceu entre os seguidores não ouve de novo a cada mensagem', :aggregate_failures do
      segue(false)
      3.times { |vez| responder("oi #{vez}") }
      expect(textos.size).to eq(3)
    end

    # A mensagem chega pelo evento de verdade: o listener síncrono decide, e os outros motores leem a decisão.
    describe 'quem responde a mensagem' do
      let(:agente) { Autonomia::Agents::Operate::ReplyJob }

      before do
        care.update!(handoff: 'assignment')
        conversation.update!(additional_attributes: { 'meta_ads_comment' => { 'care_id' => care.id, 'comment_id' => 'c-1' } })
        create(:agent_bot_inbox, inbox: inbox, agent_bot: create(:agent_bot))
        allow(Autonomia::Agents::Config).to receive(:enabled?).and_return(true)
        segue(false)
      end

      # Os motores da fila correm depois do job do caminho: a decisão não depende da ordem.
      def chega(texto, atender: true)
        create(:message, account: account, inbox: inbox, conversation: conversation.reload, message_type: :incoming, content: texto)
        perform_enqueued_jobs(only: Crm::MetaAds::ComentariosIa::ToqueJob) if atender
        evento = Events::Base.new('message.created', Time.zone.now, message: Message.incoming.order(:id).last)
        [Autonomia::Agents::Operate::MessageListener, Crm::MetaAdsComentariosIaListener].each { |motor| motor.instance.message_created(evento) }
      end

      # O que foi para o robô da caixa: ele também recebe o que o caminho manda, como toda mensagem enviada.
      def no_robo
        enqueued_jobs.select { |job| job[:job] == AgentBots::WebhookJob }.map { |job| job[:args].second['content'] }
      end

      it 'a que o caminho assume é só dele: nem o agente, nem o robô, nem a Atribuição', :aggregate_failures do
        chega('quero')

        expect(agente).not_to have_been_enqueued
        expect(no_robo).not_to include('quero')
        expect(textos.last).to include('Falta só um passo')
        expect(entrega).not_to have_received(:call)
      end

      it 'com o caminho calado, o agente, o robô e a Atribuição continuam', :aggregate_failures do
        2.times { |vez| chega("oi #{vez}") }
        expect(path.reload.reminded_at).to be_present

        chega('e o preço?')

        expect(agente).to have_been_enqueued.once
        expect(no_robo).to include('e o preço?')
        expect(textos.size).to eq(3)
        expect(entrega).to have_received(:call).once
      end

      it 'calado, ele ainda entrega a quem passou a seguir' do
        2.times { |vez| chega("oi #{vez}") }
        segue(true)
        chega('segui!')

        expect(textos.last).to eq('Aqui está o guia!')
      end

      it 'a segunda mensagem, enquanto a primeira é atendida, fica com o agente', :aggregate_failures do
        expect { chega('quero', atender: false) }.not_to have_enqueued_job(agente)
        expect { chega('oi?', atender: false) }.to have_enqueued_job(agente)
      end

      it 'depois de receber, a conversa é do agente' do
        segue(true)
        chega('quero')

        expect { chega('e o preço?') }.to have_enqueued_job(agente)
      end
    end

    it 'depois de a equipe escrever, a IA não entra na conversa' do
      segue(true)
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, sender: create(:user, account: account))
      responder('quero')

      expect(textos.size).to eq(1)
    end
  end

  it 'o dono trocou para entrega direta depois do botão: entrega sem conferir nada' do
    abrir
    care.update!(delivery: 'direct')
    tocar

    expect(textos.last).to eq('Aqui está o guia!')
  end
end
