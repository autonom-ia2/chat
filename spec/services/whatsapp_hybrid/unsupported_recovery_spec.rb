require 'rails_helper'

# chat#1489: uma tentativa de recuperar a bolha "não suportada" pelo motor. Só preenche com certeza; qualquer condição
# do casamento que falte deixa o aviso. A IA é chamada uma vez se a recuperação chegar em até 2 minutos.
describe WhatsappHybrid::UnsupportedRecovery do
  include_context 'with a pending unsupported hybrid message'

  let(:reply_job) { Autonomia::Agents::Operate::ReplyJob }
  let(:agent_inbox) do
    agent = Autonomia::Agents::Agent.create!(account: account, name: 'Lia', agent_type: 'custom', status: :active,
                                             enabled: true, instruction: 'Atenda o cliente.')
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: create(:agent_bot, account: account))
  end

  before do
    allow(Autonomia::Agents::Config).to receive(:enabled?).and_return(true)
    allow(Autonomia::Agents::Operate).to receive(:eligible_agent_inbox).and_return(agent_inbox)
  end

  def attempt!
    described_class.new(message).attempt!
  end

  def attributes
    message.reload.content_attributes
  end

  describe 'recuperada' do
    it 'põe o texto do modelo na própria mensagem, tira o aviso e chama a IA uma vez' do
      stub_engine

      expect { expect(attempt!).to eq(:done) }.to have_enqueued_job(reply_job).with(conversation.id, message.id, 'settle').exactly(:once)

      expect(message.reload.content).to eq("#{template_body}\n\n1. Já paguei")
      expect(attributes).not_to have_key('is_unsupported')
      expect(attributes).to include('hybrid_recovery' => 'recovered', 'recovered_via' => 'web', 'whatsapp_web_id' => web_id,
                                    'unsupported_error_code' => 131_060)
    end

    it 'modelo com imagem no cabeçalho: o texto vai ao content e a marca da imagem vai aos atributos (a bolha avisa)' do
      template = { 'Format' => nil, 'hydratedTemplate' => {
        'Title' => { 'ImageMessage' => { 'mimetype' => 'image/jpeg' } }, 'hydratedContentText' => template_body
      } }
      stub_engine(engine_message('_data' => { 'Message' => { 'templateMessage' => template } }))

      attempt!

      expect(message.reload.content).to eq(template_body)
      expect(attributes).to include('hybrid_recovery' => 'recovered', 'hybrid_recovery_header' => 'image')
    end

    it 'grava mesmo com o limite de enxurrada da conversa estourado (rajada de mensagens)' do
      message
      stub_engine

      with_modified_env('CONVERSATION_MESSAGE_PER_MINUTE_LIMIT' => '1') do
        expect(message.valid?).to be(false)
        expect(attempt!).to eq(:done)
      end

      expect(message.reload.content).to eq("#{template_body}\n\n1. Já paguei")
      expect(attributes['hybrid_recovery']).to eq('recovered')
    end

    it 'sem arquivo no cabeçalho, não grava a marca' do
      stub_engine

      attempt!

      expect(attributes).not_to have_key('hybrid_recovery_header')
    end

    it 'a mesma mensagem devolvida por dois chats do contato conta uma vez' do
      contact.update!(custom_attributes: { 'waha_whatsapp_chat_id' => '551137016094@c.us' })
      stub_engine
      stub_request(:get, "https://waha.test/api/hybrid-test/chats/551137016094@c.us/messages/#{web_id}?downloadMedia=false")
        .to_return(status: 200, body: engine_message.to_json, headers: { 'Content-Type' => 'application/json' })

      attempt!

      expect(attributes['hybrid_recovery']).to eq('recovered')
    end

    it 'mantém a posição e o horário da mensagem' do
      # Relido do banco: no Linux o created_at em memória tem nanossegundos e o Postgres guarda microssegundos.
      created_at = message.reload.created_at
      stub_engine

      expect { attempt! }.not_to(change { conversation.messages.count })
      expect(message.reload.created_at).to eq(created_at)
    end

    it 'avisa a tela pelo message_updated normal' do
      stub_engine
      allow(Rails.configuration.dispatcher).to receive(:dispatch).and_call_original

      attempt!

      expect(Rails.configuration.dispatcher).to have_received(:dispatch).with('message.updated', anything, hash_including(message: message))
    end

    it 'é idempotente: a segunda tentativa não muda nada nem chama a IA de novo' do
      stub_engine
      attempt!
      message.reload

      expect { expect(attempt!).to eq(:done) }.not_to have_enqueued_job(reply_job)
      expect(message.reload.content).to eq("#{template_body}\n\n1. Já paguei")
    end

    it 'depois de 2 minutos recupera, mas não chama a IA' do
      stub_engine

      travel_to(message.created_at + 2.minutes + 1.second) do
        expect { attempt! }.not_to have_enqueued_job(reply_job)
      end
      expect(attributes['hybrid_recovery']).to eq('recovered')
    end

    it 'grava sobre o registro relido sob trava: não apaga chave escrita por outro processo' do
      stale = Message.find(message.id)
      written = message.content_attributes.to_h.merge('translations' => { 'en' => 'x' })
      message.update_columns(content_attributes: written) # rubocop:disable Rails/SkipsModelValidations
      stub_engine

      described_class.new(stale).attempt!

      expect(attributes).to include('translations' => { 'en' => 'x' }, 'hybrid_recovery' => 'recovered')
    end
  end

  describe 'ainda não dá (tenta de novo)' do
    it 'motor sem a mensagem (404)' do
      stub_engine({ message: 'not found' }, status: 404)

      expect(attempt!).to eq(:retry)
      expect(attributes['hybrid_recovery']).to eq('pending')
    end

    it 'motor com erro ou sem resposta' do
      stub_engine({ error: 'x' }, status: 500)
      expect(attempt!).to eq(:retry)

      stub_request(:get, engine_url).to_timeout
      expect(attempt!).to eq(:retry)
      expect(attributes['hybrid_recovery']).to eq('pending')
    end

    it 'conexão desconectada agora: nem pergunta ao motor' do
      connection.update!(status: 'disconnected')

      expect(attempt!).to eq(:retry)
      expect(a_request(:get, engine_url)).not_to have_been_made
    end
  end

  describe 'casamento que falha mantém o aviso' do
    shared_examples 'keeps the notice' do |reason|
      it "falha com #{reason} e não chama a IA" do
        expect { expect(attempt!).to eq(:done) }.not_to have_enqueued_job(reply_job)

        expect(message.reload.content).to eq(placeholder)
        expect(attributes).to include('is_unsupported' => true, 'hybrid_recovery' => 'failed', 'hybrid_recovery_reason' => reason)
      end
    end

    context 'when the id differs' do
      before { stub_engine(engine_message('id' => 'false_5511937016094@c.us_OUTRO')) }

      it_behaves_like 'keeps the notice', 'mismatch'
    end

    context 'when the message is fromMe' do
      before { stub_engine(engine_message('fromMe' => true)) }

      it_behaves_like 'keeps the notice', 'mismatch'
    end

    context 'when fromMe is missing' do
      before { stub_engine(engine_message.except('fromMe')) }

      it_behaves_like 'keeps the notice', 'mismatch'
    end

    context 'when the sender is not the contact' do
      before { stub_engine(engine_message('from' => '5511999990000@c.us')) }

      it_behaves_like 'keeps the notice', 'mismatch'
    end

    context 'when the sender is a group' do
      before { stub_engine(engine_message('from' => '120363000000000000@g.us')) }

      it_behaves_like 'keeps the notice', 'mismatch'
    end

    context 'when two different messages match' do
      before do
        contact.update!(custom_attributes: { 'waha_whatsapp_lid' => '123456789@lid' })
        stub_engine([engine_message, engine_message('id' => "false_123456789@lid_#{web_id}", 'from' => '123456789@lid')])
      end

      it_behaves_like 'keeps the notice', 'ambiguous'
    end
  end

  it 'a mesma mensagem repetida na resposta conta uma vez' do
    stub_engine([engine_message, engine_message])

    attempt!

    expect(attributes['hybrid_recovery']).to eq('recovered')
  end

  describe 'resposta 200 sem mensagem utilizável: tenta de novo até o prazo' do
    it 'corpo que não é objeto' do
      [[], 'ok', nil, [1, 'x']].each do |body|
        stub_engine(body)

        expect(attempt!).to eq(:retry)
      end
      expect(attributes['hybrid_recovery']).to eq('pending')
    end

    it 'conteúdo que ainda não chegou ao motor (_data.Message vazio ou ausente)' do
      [{ 'Message' => {} }, { 'Info' => {} }].each do |data|
        stub_engine(engine_message('_data' => data))

        expect(attempt!).to eq(:retry)
      end
      expect(message.reload.content).to eq(placeholder)
      expect(attributes['hybrid_recovery']).to eq('pending')
    end
  end

  it 'tipo que não lemos (protocolo, reação…): falha na hora com unreadable e mantém o aviso' do
    stub_engine(engine_message('_data' => { 'Message' => { 'protocolMessage' => { 'type' => 0 } } }))

    expect(attempt!).to eq(:done)
    expect(message.reload.content).to eq(placeholder)
    expect(attributes).to include('is_unsupported' => true, 'hybrid_recovery' => 'failed', 'hybrid_recovery_reason' => 'unreadable')
  end

  it 'a mesma mensagem com id composto diferente (outro chat) e o mesmo remetente conta uma vez' do
    stub_engine([engine_message, engine_message('id' => "false_5511937016094@s.whatsapp.net_#{web_id}",
                                                'from' => '5511937016094@s.whatsapp.net')])

    attempt!

    expect(attributes['hybrid_recovery']).to eq('recovered')
  end

  it 'aceita o remetente em @s.whatsapp.net (mesmo número)' do
    stub_engine(engine_message('from' => '5511937016094@s.whatsapp.net'))

    attempt!

    expect(attributes['hybrid_recovery']).to eq('recovered')
  end

  it 'aceita o remetente @lid que o motor guardou no contato' do
    contact.update!(custom_attributes: { 'waha_whatsapp_lid' => '123456789@lid' })
    stub_engine(engine_message('from' => '123456789@lid'))

    expect(attempt!).to eq(:done)
    expect(attributes['hybrid_recovery']).to eq('recovered')
  end

  describe 'remetente @lid que o contato não tem guardado (#3751)' do
    let(:lid) { '123456789@lid' }
    let(:lid_url) { 'https://waha.test/api/hybrid-test/lids/123456789%40lid' }

    def stub_lid(phone, status: 200)
      stub_request(:get, lid_url).to_return(status: status, body: { 'lid' => lid, 'pn' => phone }.to_json,
                                            headers: { 'Content-Type' => 'application/json' })
    end

    before { stub_engine(engine_message('id' => "false_#{lid}_#{web_id}", 'from' => lid)) }

    it 'a sessão diz que o lid é o telefone do contato: recupera e guarda o lid no contato' do
      stub_lid('5511937016094@c.us')

      expect(attempt!).to eq(:done)

      expect(attributes['hybrid_recovery']).to eq('recovered')
      expect(contact.reload.custom_attributes).to include('waha_whatsapp_lid' => lid)
      expect(contact.custom_attributes).not_to have_key('waha_whatsapp_chat_id')
    end

    it 'celular brasileiro antigo: a sessão devolve o número sem o 9 e ainda é o contato' do
      contact.update!(phone_number: '+5511987654321')
      stub_request(:get, "https://waha.test/api/hybrid-test/chats/5511987654321@c.us/messages/#{web_id}?downloadMedia=false")
        .to_return(status: 200, body: engine_message('id' => "false_#{lid}_#{web_id}", 'from' => lid).to_json,
                   headers: { 'Content-Type' => 'application/json' })
      stub_lid('551187654321@c.us')

      attempt!

      expect(attributes['hybrid_recovery']).to eq('recovered')
    end

    it 'guarda o lid sem apagar atributo que outro processo gravou no contato' do
      stub_lid('5511937016094@c.us')
      message
      Contact.find(contact.id).update!(custom_attributes: { 'plano' => 'ouro' })

      attempt!

      expect(contact.reload.custom_attributes).to include('plano' => 'ouro', 'waha_whatsapp_lid' => lid)
    end

    it 'lid de outro telefone: fica com o aviso (mismatch) e não guarda nada' do
      stub_lid('5511999990000@c.us')

      attempt!

      expect(attributes).to include('hybrid_recovery' => 'failed', 'hybrid_recovery_reason' => 'mismatch')
      expect(contact.reload.custom_attributes).not_to have_key('waha_whatsapp_lid')
    end

    it 'a sessão não conhece o telefone do lid: fica com o aviso (mismatch)' do
      stub_lid(nil)

      attempt!

      expect(attributes).to include('hybrid_recovery' => 'failed', 'hybrid_recovery_reason' => 'mismatch')
    end

    it 'a sessão não acha o lid (404): fica com o aviso (mismatch)' do
      stub_request(:get, lid_url).to_return(status: 404, body: '{}', headers: { 'Content-Type' => 'application/json' })

      attempt!

      expect(attributes).to include('hybrid_recovery' => 'failed', 'hybrid_recovery_reason' => 'mismatch')
    end

    it 'lid já guardado no contato: não pergunta à sessão' do
      contact.update!(custom_attributes: { 'waha_whatsapp_lid' => lid })

      attempt!

      expect(attributes['hybrid_recovery']).to eq('recovered')
      expect(a_request(:get, lid_url)).not_to have_been_made
    end

    it 'motor sem resposta na consulta do lid: sobe o erro para o job tentar de novo, sem falhar a mensagem' do
      stub_request(:get, lid_url).to_return(status: 502, body: '')

      expect { attempt! }.to raise_error(Waha::Client::Error)
      expect(attributes['hybrid_recovery']).to eq('pending')
    end

    it 'conexão caída na consulta do lid: vira Waha::Client::Timeout (passageiro para o job)' do
      stub_request(:get, lid_url).to_raise(Errno::ECONNRESET)

      expect { attempt! }.to raise_error(Waha::Client::Timeout)
      expect(attributes['hybrid_recovery']).to eq('pending')
    end
  end

  it 'sessão de outra caixa: nunca pergunta ao motor por ela (isolamento entre caixas)' do
    other_inbox = create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
    connection.update!(inbox: other_inbox, account: other_inbox.account)

    expect(attempt!).to eq(:retry)
    expect(a_request(:get, engine_url)).not_to have_been_made
  end

  it 'contato sem número: falha com chat_unknown sem perguntar ao motor' do
    contact.update!(phone_number: nil, custom_attributes: { 'waha_whatsapp_lid' => '123456789@lid' })

    expect(attempt!).to eq(:done)
    expect(attributes).to include('hybrid_recovery' => 'failed', 'hybrid_recovery_reason' => 'chat_unknown')
  end

  it 'só põe na URL do motor id e chat id sem caracteres de caminho' do
    expect(described_class.safe_web_id?(web_id)).to be(true)
    expect(described_class.safe_web_id?('3EB0/../sessions')).to be(false)
    expect(described_class.safe_web_id?('')).to be(false)

    contact.update!(custom_attributes: { 'waha_whatsapp_chat_id' => '55/../x@c.us' })
    stub_engine

    attempt!

    expect(a_request(:get, engine_url)).to have_been_made.once
  end

  it 'id gravado inválido: falha sem perguntar ao motor' do
    message.update!(content_attributes: message.content_attributes.merge('whatsapp_web_id' => 'a/b'))

    expect(attempt!).to eq(:done)
    expect(attributes).to include('hybrid_recovery' => 'failed', 'hybrid_recovery_reason' => 'invalid_id')
  end

  it 'fail! que não muda nada (já resolvida) não registra falha no log' do
    message.update!(content_attributes: message.content_attributes.merge('hybrid_recovery' => 'recovered'))
    allow(Rails.logger).to receive(:info)

    described_class.new(message).fail!('timeout')

    expect(Rails.logger).not_to have_received(:info).with(a_string_including('recovery failed'))
    expect(attributes['hybrid_recovery']).to eq('recovered')
  end

  it 'flag desligada no meio: falha com disabled' do
    account.disable_features!(described_class::FEATURE)

    expect(attempt!).to eq(:done)
    expect(attributes).to include('hybrid_recovery' => 'failed', 'hybrid_recovery_reason' => 'disabled')
  end

  describe 'mídia (fica para a PR 3)' do
    it 'com legenda: guarda a legenda, falha com media e chama a IA pela legenda' do
      stub_engine(engine_message('hasMedia' => true,
                                 '_data' => { 'Message' => { 'imageMessage' => { 'caption' => 'Foto do produto' } } }))

      expect { attempt! }.to have_enqueued_job(reply_job).with(conversation.id, message.id, 'settle').exactly(:once)

      expect(message.reload.content).to eq('Foto do produto')
      expect(attributes).not_to have_key('is_unsupported')
      expect(attributes).to include('hybrid_recovery' => 'failed', 'hybrid_recovery_reason' => 'media',
                                    'hybrid_recovery_header' => 'image')
      expect(attributes).not_to have_key('hybrid_recovered_at')
    end

    it 'vídeo com legenda: marca que havia um arquivo (media)' do
      stub_engine(engine_message('_data' => { 'Message' => { 'videoMessage' => { 'caption' => 'Olha isso' } } }))

      attempt!

      expect(attributes).to include('hybrid_recovery_header' => 'media', 'hybrid_recovery_reason' => 'media')
    end

    it 'sem legenda: o aviso fica' do
      stub_engine(engine_message('hasMedia' => true, '_data' => { 'Message' => { 'audioMessage' => { 'seconds' => 4 } } }))

      expect { attempt! }.not_to have_enqueued_job(reply_job)

      expect(message.reload.content).to eq(placeholder)
      expect(attributes).to include('is_unsupported' => true, 'hybrid_recovery' => 'failed', 'hybrid_recovery_reason' => 'media')
    end

    it 'visualização única: não abre, fica com o aviso (falha com media)' do
      stub_engine(engine_message('_data' => { 'Message' => { 'viewOnceMessageV2' => {
                                   'message' => { 'imageMessage' => { 'caption' => 'só uma vez' } }
                                 } } }))

      attempt!

      expect(message.reload.content).to eq(placeholder)
      expect(attributes).to include('is_unsupported' => true, 'hybrid_recovery_reason' => 'media')
    end
  end

  it 'a resposta do humano depois do aviso: recupera, mas não chama a IA (regra no RecoveryAiWake)' do
    stub_engine
    message
    create(:message, message_type: :outgoing, conversation: conversation, account: account, inbox: inbox,
                     sender: create(:user, account: account), content: 'Oi!')

    expect { attempt! }.not_to have_enqueued_job(reply_job)
    expect(attributes['hybrid_recovery']).to eq('recovered')
  end

  describe 'hybrid_recovered_at e aviso whatsapp_hybrid.message_recovered' do
    let(:events) { [] }

    around do |example|
      callback = ->(*args) { events << ActiveSupport::Notifications::Event.new(*args).payload }
      ActiveSupport::Notifications.subscribed(callback, 'whatsapp_hybrid.message_recovered') { example.run }
    end

    it 'recuperada: grava o horário no mesmo update e publica uma vez, só com os 3 ids' do
      stub_engine

      freeze_time do
        attempt!

        expect(attributes['hybrid_recovered_at']).to eq(Time.current.utc.iso8601)
      end
      expect(events).to eq([{ message_id: message.id, conversation_id: conversation.id, account_id: account.id }])
    end

    it 'falha não grava o horário nem publica' do
      stub_engine(engine_message('fromMe' => true))

      attempt!

      expect(attributes).not_to have_key('hybrid_recovered_at')
      expect(events).to be_empty
    end

    it 'o assinante do Multifunil (#1642) recebe o mesmo nome e os mesmos ids' do
      stub_engine
      allow(Crm::Subjects::MensagemRecuperada).to receive(:call)

      attempt!

      expect(Crm::Subjects::MensagemRecuperada).to have_received(:call)
        .with({ message_id: message.id, conversation_id: conversation.id, account_id: account.id }).once
    end

    it 'depois do commit: dentro de uma transação nada sai antes do fim do bloco, e sai exatamente um' do
      stub_engine

      Message.transaction do
        attempt!
        expect(events).to be_empty
      end

      expect(events.size).to eq(1)
    end

    it 'primeiro a IA, depois o aviso' do
      stub_engine
      order = []
      allow(WhatsappHybrid::RecoveryAiWake).to receive(:call) { order << :wake }
      ActiveSupport::Notifications.subscribed(->(*) { order << :announce }, 'whatsapp_hybrid.message_recovered') { attempt! }

      expect(order).to eq(%i[wake announce])
    end

    it 'assinante com erro não derruba a recuperação: vai ao tracker' do
      stub_engine
      tracker = instance_double(ChatwootExceptionTracker, capture_exception: nil)
      allow(ChatwootExceptionTracker).to receive(:new).and_return(tracker)
      failing = ->(*) { raise ArgumentError, 'assinante quebrado' }

      result = ActiveSupport::Notifications.subscribed(failing, 'whatsapp_hybrid.message_recovered') { attempt! }

      expect(result).to eq(:done)
      expect(attributes['hybrid_recovery']).to eq('recovered')
      expect(tracker).to have_received(:capture_exception)
    end

    it 'o job rodando de novo numa mensagem já recuperada não publica outra vez' do
      stub_engine
      attempt!

      described_class.new(message.reload).attempt!
      WhatsappHybrid::RecoverUnsupportedJob.perform_now(message.id)

      expect(events.size).to eq(1)
    end
  end

  describe 'falha avisa a IA (Operate::NaoSuportada)' do
    it 'chama NaoSuportada.falhou uma vez, só quando a falha é nova' do
      allow(Autonomia::Agents::Operate::NaoSuportada).to receive(:falhou)
      stub_engine(engine_message('fromMe' => true))

      attempt!
      described_class.new(message.reload).fail!('timeout')

      expect(Autonomia::Agents::Operate::NaoSuportada).to have_received(:falhou).once
    end

    it 'recuperada não chama falhou' do
      allow(Autonomia::Agents::Operate::NaoSuportada).to receive(:falhou)
      stub_engine

      attempt!

      expect(Autonomia::Agents::Operate::NaoSuportada).not_to have_received(:falhou)
    end
  end

  describe 'falha depois de gravar não volta para nova tentativa' do
    let(:tracker) { instance_double(ChatwootExceptionTracker, capture_exception: nil) }

    before do
      allow(ChatwootExceptionTracker).to receive(:new).and_return(tracker)
      allow(Autonomia::Agents::Operate::NaoSuportada).to receive(:depois_de_gravar_falhou)
    end

    it 'erro ao chamar a IA: fica recuperada, registra o motivo e vai ao tracker' do
      stub_engine
      allow(WhatsappHybrid::RecoveryAiWake).to receive(:call).and_raise(Redis::CannotConnectError)

      expect(attempt!).to eq(:done)
      expect(attributes['hybrid_recovery']).to eq('recovered')
      expect(Autonomia::Agents::Operate::NaoSuportada).to have_received(:depois_de_gravar_falhou)
        .with(message, 'recuperacao_acordar_falhou')
      expect(tracker).to have_received(:capture_exception).once
    end

    it 'erro ao passar a falha para as pessoas: fica failed e registra o motivo' do
      stub_engine(engine_message('fromMe' => true))
      allow(Autonomia::Agents::Operate::NaoSuportada).to receive(:falhou).and_raise(Redis::CannotConnectError)

      expect(attempt!).to eq(:done)
      expect(attributes['hybrid_recovery']).to eq('failed')
      expect(Autonomia::Agents::Operate::NaoSuportada).to have_received(:depois_de_gravar_falhou)
        .with(message, 'recuperacao_passagem_falhou')
      expect(tracker).to have_received(:capture_exception).once
    end

    it 'erro de banco que o NaoSuportada já capturou por dentro não vai de novo ao tracker' do
      stub_engine(engine_message('fromMe' => true))
      allow(Autonomia::Agents::Operate::NaoSuportada).to receive(:falhou).and_call_original
      allow(Autonomia::Agents::Operate).to receive(:eligible_agent_inbox).and_raise(ActiveRecord::StatementInvalid, 'x')

      attempt!

      expect(tracker).to have_received(:capture_exception).once
      expect(Autonomia::Agents::Operate::NaoSuportada).not_to have_received(:depois_de_gravar_falhou)
    end

    it 'o job não agenda outra tentativa' do
      stub_engine
      allow(WhatsappHybrid::RecoveryAiWake).to receive(:call).and_raise(Redis::CannotConnectError)

      expect { WhatsappHybrid::RecoverUnsupportedJob.perform_now(message.id) }
        .not_to have_enqueued_job(WhatsappHybrid::RecoverUnsupportedJob)
    end
  end
end
