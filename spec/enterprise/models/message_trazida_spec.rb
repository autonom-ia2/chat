require 'rails_helper'

# #3326 — o que o `history_import` sozinho não cala: transcrição paga, monitores de conversa, tradução e as guardas do Captain.
RSpec.describe 'Mensagem trazida do histórico', :aggregate_failures do # rubocop:disable RSpec/DescribeClass
  include ActiveJob::TestHelper
  include_context 'with caixa que voltou'

  let(:trazida) { trazida_em_andamento }
  let(:ontem) { agora - 1.day }
  let(:audio) { Rack::Test::UploadedFile.new(Rails.root.join('spec/assets/sample.mp3'), 'audio/mpeg') }

  it 'o áudio não vai para a transcrição paga nem avisa as telas e os webhooks' do
    eventos = []
    allow(Rails.configuration.dispatcher).to receive(:dispatch) { |nome, *| eventos << nome }
    trazida

    expect { gravar(trazida, do_historico('A1', hora: ontem, texto: nil), arquivos: [audio]) }
      .not_to have_enqueued_job(Messages::AudioTranscriptionJob)

    expect(Message.importadas(trazida.id).sole.attachments.sole.file_type).to eq('audio')
    expect(eventos).to be_empty
  end

  it 'não entra nos monitores de conversa' do
    account.enable_features!('reports', 'conversation_monitors')
    create(:conversation_monitor, account: account, created_at: 3.days.ago)

    gravar(trazida, do_historico('M1', hora: ontem, texto: 'Quero cancelar'))
    gravar(trazida, do_historico('M2', hora: ontem, texto: 'Ok', nossa: true))

    expect(ConversationMonitors::WorkItem.where(conversation: caixa.conversations)).to be_empty
  end

  it 'não é marcada para tradução, nem quando o pacote pede' do
    account.enable_features('auto_translate', 'captain_tasks')
    account.update!(auto_translate: true, translation_provider: 'captain')

    nossa = gravar(trazida, do_historico('T1', hora: ontem, nossa: true, content_attributes: { 'translate_for_contact' => true })).mensagem

    expect(nossa.content_attributes).not_to have_key('translation_pending')
  end

  it 'não faz o Captain achar que o cliente já mandou outra' do
    conversa = conversa_da_caixa
    viva = ao_vivo(conversa, :incoming, hora: agora)
    trabalho = Captain::Conversation::ResponseBuilderJob.new
    executor = Class.new { include Captain::Assistant::RunnerInstrumentationHelper }.new
    [trabalho, executor].each do |leitor|
      leitor.instance_variable_set(:@conversation, conversa)
      leitor.instance_variable_set(:@responding_to_message_id, viva.id)
    end

    gravar(trazida, do_historico('C1', hora: ontem))
    expect([trabalho, executor].map { |leitor| leitor.send(:newer_customer_message_arrived?) }).to eq([false, false])

    ao_vivo(conversa, :incoming, hora: agora + 1.second)
    expect([trabalho, executor].map { |leitor| leitor.send(:newer_customer_message_arrived?) }).to eq([true, true])
  end

  it 'as ferramentas, o encerramento e a tradução do Captain só leem as mensagens ao vivo' do
    conversa = conversa_da_caixa
    viva = ao_vivo(conversa, :incoming, hora: agora - 1.minute, content: 'Can you help me today?', content_attributes: { source_language: 'en' })
    ferramenta = Captain::Tools::BasePublicTool.new(create(:captain_assistant, account: account))
    estado = { responding_to_message_id: viva.id, conversation: { id: conversa.id } }
    lido = lambda do
      [ferramenta.send(:newer_customer_message_arrived?, estado),
       Captain::ConversationCompletionService.new(account: account, conversation_display_id: conversa.display_id)
                                             .send(:conversation_message_records).pluck(:message),
       Captain::Conversation::MessageLanguageService.new(conversation: conversa, message: viva).send(:recent_detected_messages)]
    end
    antes = lido.call

    antiga = gravar(trazida, do_historico('V1', hora: ontem, texto: 'Bom dia, preciso de ajuda')).mensagem
    antiga.update_columns(content_attributes: antiga.content_attributes.merge('source_language' => 'pt')) # rubocop:disable Rails/SkipsModelValidations

    expect(antes).to eq([false, [viva], [viva]])
    expect(lido.call).to eq(antes)
  end

  it 'o monitor que volta de uma pausa não lê a conversa por causa do histórico' do
    antiga = travel_to(caiu - 10.days) { conversa_da_caixa }
    gravar(trazida, do_historico('S1', hora: ontem))
    monitor = create(:conversation_monitor, account: account, created_at: agora - 3.days)
    leitura = monitor.scans.build(kind: 'catch_up', started_at: agora - 2.days, ended_at: agora, collection_version: monitor.collection_version)

    nova = gravar(trazida, do_historico('S2', hora: ontem, quem: '5511900000055@c.us')).mensagem.conversation
    inicial = monitor.scans.build(kind: 'initial', started_at: agora - 2.days, ended_at: agora, collection_version: monitor.collection_version)

    expect(leitura.population).to be_empty
    expect(inicial.population).to be_empty
    ao_vivo(antiga, :incoming, hora: agora - 1.hour)
    ao_vivo(nova, :incoming, hora: agora - 1.hour)
    expect(leitura.population).to contain_exactly(antiga, nova)
  end

  it 'a conversa que a importação abriu não ocupa o limite do atendente' do
    atendente = create(:user, account: account, role: :agent)
    conversa = travel_to(caiu - 1.day) { conversa_da_caixa(assignee: atendente) }
    conversa.update_columns(status: :resolved, waiting_since: nil, last_activity_at: caiu - 1.day) # rubocop:disable Rails/SkipsModelValidations
    gravar(trazida, do_historico('K1', hora: ontem))
    terminar(trazida)

    expect(conversa.reload).to have_attributes(status: 'open', assignee_id: atendente.id)
    politica = create(:agent_capacity_policy, account: account)
    create(:inbox_capacity_limit, agent_capacity_policy: politica, inbox: caixa, conversation_limit: 1)
    atendente.account_users.find_by!(account: account).update!(agent_capacity_policy: politica)
    tem_vaga = -> { Enterprise::AutoAssignment::CapacityService.new.agent_has_capacity?(atendente, caixa) }

    expect(caixa.send(:get_agent_ids_over_assignment_limit, 1)).to eq([])
    expect(tem_vaga.call).to be(true)
    ao_vivo(conversa, :incoming, hora: agora)
    expect(caixa.send(:get_agent_ids_over_assignment_limit, 1)).to eq([atendente.id])
    expect(tem_vaga.call).to be(false)
  end

  it 'três dias depois, a mensagem antiga do cliente não estoura o prazo de resposta' do
    account.enable_features!('sla')
    politica = create(:sla_policy, account: account, first_response_time_threshold: nil, resolution_time_threshold: nil)
    conversa = travel_to(caiu - 1.day) { conversa_da_caixa(status: :open) }
    conversa.update_columns(sla_policy_id: politica.id, first_reply_created_at: caiu - 1.day, waiting_since: nil) # rubocop:disable Rails/SkipsModelValidations
    create(:applied_sla, account: account, conversation: conversa, sla_policy: politica)
    gravar(trazida, do_historico('Y1', hora: ontem))
    terminar(trazida)
    do_prazo = [Sla::ProcessAccountAppliedSlasJob, Sla::ProcessAppliedSlaJob]
    prazos = -> { perform_enqueued_jobs(only: do_prazo) { Sla::TriggerSlasForAccountsJob.perform_now } }

    travel_to(agora + 3.days)
    expect(&prazos).not_to change(SlaEvent, :count)

    # Com a espera dela, estouraria.
    conversa.update_columns(waiting_since: ontem) # rubocop:disable Rails/SkipsModelValidations
    expect(&prazos).to change(SlaEvent, :count).by(1)
  end
end
