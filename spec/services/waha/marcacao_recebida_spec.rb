require 'rails_helper'
require_relative 'rich_native/inbound_context'

# #3329 — a mensagem de grupo que chega do WhatsApp traz o número de quem foi marcado, e o painel mostra o nome.
# Pessoas, números e códigos são inventados.
describe Waha::MarcacaoRecebida do
  include_context 'with a waha inbox and its connector'

  let(:channel) do
    create(:channel_api, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => '5511900000000' })
  end
  let(:grupo) { create(:contact, account: account, name: 'Grupo', identifier: '120363000000000001@g.us') }
  let(:conversation) { create(:conversation, inbox: inbox, account: account, contact: grupo) }
  let(:motor) { instance_double(Waha::Client) }
  let(:cache) { ActiveSupport::Cache::MemoryStore.new }
  let(:agenda) { [{ 'id' => '5511900000001@c.us', 'name' => 'Ana Souza' }, { 'id' => '5511900000002@c.us', 'pushname' => 'Bruno' }] }
  let(:ana) { { 'id' => '100000000000001@lid', 'text' => '@Ana Souza' } }
  let(:texto) { "👥 *Bruno (100000000000002@lid)*\n\n@100000000000001 pode ver?" }

  before do
    flag_on!
    allow(Rails).to receive(:cache).and_return(cache)
    allow(ConversaCanal::ClienteDoMotor).to receive(:para).and_return(motor)
    allow(motor).to receive_messages(contacts: agenda, group_participants: [
                                       pelo_lid(1, '5511900000001'), pelo_lid(2, '5511900000002'), pelo_lid(3, '5511900000003'),
                                       pelo_lid(9, '5511900000000')
                                     ])
  end

  def pelo_lid(numero, telefone)
    { 'id' => "10000000000000#{numero}@lid", 'pn' => "#{telefone}@c.us", 'role' => 'participant' }
  end

  def recebida(content, conversa: conversation, **)
    create(:message, message_type: :incoming, content: content, conversation: conversa, inbox: conversa.inbox, account: conversa.account,
                     sender: conversa.contact, **)
  end

  def gravar(message)
    described_class.new(Message.find(message.id)).gravar
    message.reload
  end

  def marcacoes(content)
    gravar(recebida(content)).content_attributes['whatsapp_mentions']
  end

  describe 'quando procura' do
    it 'só enfileira, sem falar com o motor' do
      message = nil
      expect { message = recebida(texto) }.to have_enqueued_job(Waha::MarcacaoRecebidaJob).once
      expect(Waha::MarcacaoRecebidaJob).to have_been_enqueued.with(message.id)
      expect(motor).not_to have_received(:group_participants)
    end

    it 'texto sem "@" e dígitos soltos não enfileira' do
      ['bom dia', '100000000000001', 'ana@exemplo.com', 'ana@100000000000001', '@100000000000001x', '@12345', '@1234567890123456', '@ 123456', '@',
       nil].each do |content|
        expect { recebida(content) }.not_to have_enqueued_job(Waha::MarcacaoRecebidaJob)
      end
    end

    it 'conversa comum, nota, enviada, histórico e outras caixas não enfileiram' do
      comum = create(:conversation, inbox: inbox, account: account)
      api = create(:channel_api, account: account).inbox
      fora = create(:conversation, inbox: api, account: account, contact: create(:contact, account: account, identifier: '120363000000000002@g.us'))

      expect do
        [comum, fora].each { |conversa| recebida(texto, conversa: conversa) }
        recebida(texto, private: true)
        recebida(texto, content_attributes: { history_import: true })
        create(:message, message_type: :outgoing, content: texto, conversation: conversation, inbox: inbox, account: account)
      end.not_to have_enqueued_job(Waha::MarcacaoRecebidaJob)
    end

    it 'sem a flag da conta, nada muda' do
      message = recebida(texto)
      account.disable_features!(Waha::RichNative::FLAG)

      expect { recebida(texto) }.not_to have_enqueued_job(Waha::MarcacaoRecebidaJob)
      expect(gravar(message).content_attributes).to be_empty
    end

    it 'a fila fora do ar não derruba a mensagem' do
      allow(Waha::MarcacaoRecebidaJob).to receive(:set).and_raise(Redis::CannotConnectError)

      expect(recebida(texto)).to be_persisted
    end
  end

  describe 'mandada pelo celular da caixa' do
    def do_celular(content, **)
      from_connector({ external_echo: true }, message_type: :outgoing, content: content, **)
    end

    it 'volta do conector com o número, e ganha o nome como a recebida' do
      message = nil
      expect { message = do_celular("*📱 Enviado do WhatsApp*\n\n@100000000000001 pode ver?") }
        .to have_enqueued_job(Waha::MarcacaoRecebidaJob).once

      gravar(message)
      expect(message.content).to eq('@100000000000001 pode ver?')
      expect(message.content_attributes).to include('external_echo' => true, 'whatsapp_mentions' => [ana])
    end

    it 'a nota e a mensagem com a marca de eco que não veio do conector não mudam' do
      expect do
        do_celular(texto, private: true)
        do_celular(texto, user: agent)
      end.not_to have_enqueued_job(Waha::MarcacaoRecebidaJob)
    end

    it 'editada no celular, procura de novo e mantém os nomes do texto anterior' do
      message = gravar(do_celular('@100000000000001 oi'))
      expect do
        from_connector({ in_reply_to: message.id, waha_edit: { text: '@100000000000002 oi', edited_wa_id: 'W2', from_me: true } },
                       message_type: :outgoing, content: '@100000000000002 oi')
      end.to have_enqueued_job(Waha::MarcacaoRecebidaJob).with(message.id)

      expect(gravar(message).content_attributes['whatsapp_mentions'].pluck('text')).to eq(['@Bruno', '@Ana Souza'])
    end

    it 'a atualização dela não leva texto novo ao conector' do
      message = gravar(do_celular('@100000000000001 oi'))
      message.update!(content_attributes: message.content_attributes.to_h.merge('external_error' => nil))
      saidas = []
      allow(WebhookJob).to receive(:perform_later) { |_url, payload, tipo, **| saidas << payload if tipo == :api_inbox_webhook }
      mudancas = { 'content_attributes' => [{}, message.content_attributes.to_h] }
      WebhookListener.instance.message_updated(Events::Base.new('message.updated', Time.zone.now, message: message, previous_changes: mudancas))

      enviado = saidas.sole[:content_attributes]
      expect(enviado).to include('external_error', 'whatsapp_mentions')
      expect(enviado).not_to have_key('waha_text')
    end
  end

  it 'a escrita no painel, que já tem a marcação, não é tocada' do
    message = create(:message, message_type: :outgoing, content: '@Ana Souza veja @100000000000002', conversation: conversation, inbox: inbox,
                               account: account, content_attributes: { 'whatsapp_mentions' => [ana] })

    expect(gravar(message).content_attributes).to eq('whatsapp_mentions' => [ana])
    expect(Waha::MarcacaoRecebidaJob).not_to have_been_enqueued
  end

  describe 'de quem é o número' do
    it 'o código ou o telefone, uma vez cada' do
      expect(marcacoes('@100000000000001 e @5511900000002, (@100000000000001)'))
        .to eq([ana, { 'id' => '5511900000002@c.us', 'text' => '@Bruno' }])
    end

    it 'número que não é de alguém do grupo fica como está' do
      message = gravar(recebida('pedido @123456789 e @100000000000008'))

      expect(message.content_attributes).not_to have_key('whatsapp_mentions')
      expect(marcacoes('@100000000000001 e @123456789')).to eq([ana])
    end

    it 'sem nome, o telefone; a própria caixa, o nome dela no painel' do
      inbox.update!(name: 'Vendas')

      expect(marcacoes('@100000000000003 @100000000000009').pluck('text')).to eq(['@+55 11 90000-0003', '@Vendas'])
    end

    it 'quando o nome guardado é outro, vale o que a conversa mostra, o mesmo da lista do @ (#3743)' do
      recebida("👥 *Ana Lima (100000000000001@lid)*\n\noi")

      expect(marcacoes('@100000000000001').pluck('text')).to eq(['@Ana Lima'])
    end

    it 'o nome não leva sinal que o painel leria como formatação ou link' do
      create(:contact, account: account, phone_number: '+5511900000003', name: '*Caio* [oi](x) \\ `{{a}}` | ~_')

      expect(marcacoes('@100000000000003').pluck('text')).to eq(['@Caio oi (x) a'])
    end
  end

  describe 'a gravação' do
    it 'muda só a marcação: nem o texto, nem data, ordem, não lida ou conversa' do
      message = recebida(texto)
      agora = -> { [message.reload.attributes.except('content_attributes'), conversation.reload.attributes, conversation.unread_messages.count] }
      antes = agora.call

      travel(1.hour) { gravar(message) }

      expect(agora.call).to eq(antes)
      expect(message.content_attributes).to eq('whatsapp_mentions' => [ana])
    end

    it 'avisa o painel aberto e mais ninguém' do
      create(:inbox_member, inbox: inbox, user: agent)
      message = recebida(texto)
      allow(Rails.configuration.dispatcher).to receive(:dispatch)
      clear_enqueued_jobs

      gravar(message)

      expect(Rails.configuration.dispatcher).not_to have_received(:dispatch)
      expect(enqueued_jobs.pluck('job_class')).to eq(['ActionCableBroadcastJob'])
      dados = hash_including(id: message.id, content: texto, content_attributes: { 'whatsapp_mentions' => [ana] })
      expect(ActionCableBroadcastJob).to have_been_enqueued.with(include(agent.pubsub_token), 'message.updated', dados)
    end

    it 'repetida, não grava nem avisa de novo' do
      message = gravar(recebida(texto))
      clear_enqueued_jobs

      gravar(message)

      expect(enqueued_jobs).to be_empty
    end

    # A mensagem muda enquanto o motor responde: [o que mudou nela, o que fica gravado].
    {
      'reagida' => [{ content_attributes: { 'reactions' => ['👍'] } }, { 'reactions' => ['👍'], 'whatsapp_mentions' => [:ana] }],
      'apagada' => [{ content: 'Mensagem apagada', content_attributes: { 'deleted' => true } }, { 'deleted' => true }]
    }.each do |nome, (mudanca, gravado)|
      it "a mensagem #{nome} no meio da busca fica certa" do
        message = recebida(texto)
        allow(motor).to receive(:group_participants) do
          Message.find(message.id).update!(mudanca)
          [pelo_lid(1, '5511900000001')]
        end

        esperado = gravado.transform_values { |valor| valor == [:ana] ? [ana] : valor }
        expect(gravar(message).content_attributes).to eq(esperado)
      end
    end
  end

  describe 'o motor' do
    let(:erro) { Waha::Client::Error.new('WAHA GET /api/5511900000000/groups/x -> 500', status: 500) }

    it 'responde uma vez para todas as mensagens do grupo, e a lista serve também à tela' do
      3.times { expect(marcacoes(texto)).to eq([ana]) }

      expect(motor).to have_received(:group_participants).once
      expect(Waha::PessoasDoGrupo.new(conversation).lista.pluck(:name)).to eq(['Ana Souza', 'Bruno', nil])
    end

    it 'fora do ar: a mensagem fica com o número, e só há nova tentativa 1 minuto depois' do
      allow(motor).to receive(:group_participants).and_raise(erro)
      allow(Rails.logger).to receive(:warn)

      3.times { expect(marcacoes(texto)).to be_nil }
      expect(motor).to have_received(:group_participants).once
      aviso = "[waha] marcação recebida sem a lista do grupo conversation=#{conversation.id} Waha::Client::Error status=500"
      expect(Rails.logger).to have_received(:warn).with(aviso).once

      travel(61.seconds) { marcacoes(texto) }
      expect(motor).to have_received(:group_participants).twice
    end

    it 'sem a agenda, a lista incompleta também não é pedida a cada mensagem' do
      allow(motor).to receive(:contacts).and_raise(erro)

      3.times { expect(marcacoes(texto).pluck('text')).to eq(['@+55 11 90000-0001']) }
      expect(motor).to have_received(:group_participants).once
    end

    it 'enquanto uma mensagem pergunta, a outra espera a vez em vez de perguntar também' do
      outra = recebida(texto)
      allow(motor).to receive(:group_participants) do
        expect { gravar(outra) }.to raise_error(described_class::SemVaga)
        [pelo_lid(1, '5511900000001')]
      end

      expect(marcacoes(texto)).to eq([ana])
      expect(gravar(outra).content_attributes['whatsapp_mentions']).to eq([ana])
      expect(motor).to have_received(:group_participants).once
    end
  end

  it 'quem perguntava morreu no meio: a outra mensagem pergunta antes de acabarem as tentativas dela' do
    allow(motor).to receive(:group_participants).and_raise(StandardError, 'caiu')
    expect { marcacoes(texto) }.to raise_error(StandardError, 'caiu')
    allow(motor).to receive(:group_participants).and_return([pelo_lid(1, '5511900000001')])

    expect { marcacoes(texto) }.to raise_error(described_class::SemVaga)
    travel(21.seconds) { expect(marcacoes(texto)).to eq([ana]) }
  end

  describe 'a mensagem editada' do
    def editar(message, content, from_me: false)
      from_connector({ in_reply_to: message.id, waha_edit: { text: content, edited_wa_id: 'W2', from_me: from_me } }, content: content)
    end

    it 'procura de novo, e o texto anterior continua com o nome' do
      message = gravar(recebida('@100000000000001 oi'))

      expect { editar(message, '@100000000000002 oi') }.to have_enqueued_job(Waha::MarcacaoRecebidaJob).with(message.id)
      expect(message.reload.content_attributes['whatsapp_mentions']).to eq([ana])
      expect(gravar(message).content_attributes['whatsapp_mentions']).to contain_exactly(ana, { 'id' => '100000000000002@lid', 'text' => '@Bruno' })
      expect(message.content_attributes['edit_history'].sole['content']).to eq('@100000000000001 oi')
    end

    it 'sem marcação no texto novo, não procura' do
      message = recebida('oi')

      expect { editar(message, 'bom dia') }.not_to have_enqueued_job(Waha::MarcacaoRecebidaJob)
    end
  end

  it 'a citação de uma mensagem de outra conversa leva o nome junto' do
    citada = gravar(recebida(texto))
    nova = create(:conversation, inbox: inbox, account: account, contact: grupo)
    do_celular = gravar(from_connector({ external_echo: true }, message_type: :outgoing, content: texto))
    com_nome, sem_nome, nossa = [citada, recebida('oi'), do_celular].map do |alvo|
      from_connector({ waha_quote: { chatwoot_message_id: alvo.id } }, target_conversation: nova).content_attributes['quoted_message']
    end

    expect(com_nome).to include('content' => texto, 'whatsapp_mentions' => [ana])
    expect(sem_nome).not_to have_key('whatsapp_mentions')
    expect(nossa).to include('from_phone' => true, 'whatsapp_mentions' => [ana])
  end
end
