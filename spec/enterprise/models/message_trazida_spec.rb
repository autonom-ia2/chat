require 'rails_helper'

# #3326 — o que o `history_import` sozinho não cala: transcrição paga, monitores de conversa, tradução e as guardas do Captain.
RSpec.describe 'Mensagem trazida do histórico', :aggregate_failures do # rubocop:disable RSpec/DescribeClass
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
end
