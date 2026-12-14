require 'rails_helper'

# #3506: o toque que chega antes da linha da ligação não espera job agendado; a linha, quando o conector a grava,
# dispara o toque na hora (Waha::Ligacoes::ToquePendente + Waha::Ligacoes::LinhaListener).
describe Waha::Ligacoes::StatusJob do
  let(:channel) do
    create(:channel_api, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true })
  end
  let(:inbox) { channel.inbox }
  let(:account) { channel.account }
  let(:conversation) { create(:conversation, inbox: inbox, account: account) }
  let(:evento) { { 'id' => 'C1', 'from' => '5511900000001@c.us', 'isVideo' => false, 'isGroup' => false, 'status' => 'ringing' } }

  before do
    account.enable_features!('ligacoes_no_painel')
    allow(ActionCable.server).to receive(:broadcast)
  end

  # A linha como o conector a grava (Waha::RichNative::Inbound::Call): escrita interna, senão o ContractGuard tira o
  # waha_call_summary na criação.
  def linha(extra = {})
    resumo = { 'call_id' => 'C1', 'outcome' => 'ringing', 'is_video' => false, 'at' => Time.current.iso8601 }
    mensagem = build(:message, message_type: :activity, inbox: inbox, account: account, conversation: conversation,
                               content: 'Ligação de voz recebida', content_attributes: { 'waha_call_summary' => resumo }.merge(extra))
    Waha::RichNative::InternalWrite.mark!(mensagem).save!
    mensagem
  end

  def jobs_do_toque
    ActiveJob::Base.queue_adapter.enqueued_jobs.select { |job| job[:job] == described_class }
  end

  def ligacao
    Call.waha.find_by(inbox_id: inbox.id, provider_call_id: 'C1')
  end

  it 'toque antes da linha: nada agendado; a linha, quando chega, põe o toque na fila sem espera e sem o número' do
    described_class.perform_now('s1', evento)

    expect(ligacao).to be_nil
    expect(jobs_do_toque).to be_empty

    linha

    expect(jobs_do_toque.size).to eq(1)
    job = jobs_do_toque.first
    sessao, guardado = ActiveJob::Arguments.deserialize(job[:args])
    expect(job[:at]).to be_nil
    expect(sessao).to eq('s1')
    expect(guardado).to include('id' => 'C1', 'status' => 'ringing')
    expect(guardado).not_to have_key('from')
  end

  it 'toque antes da linha: o painel toca assim que a linha chega' do
    # O Toque toca para quem cuida da conversa (sem ninguém na conta, não haveria para quem tocar).
    agente = create(:user, account: account, role: :agent)
    conversation.update!(assignee: agente)
    described_class.perform_now('s1', evento)
    linha

    perform_enqueued_jobs(only: described_class)

    expect(ligacao).to have_attributes(status: 'ringing', conversation_id: conversation.id)
    expect(ActionCable.server).to have_received(:broadcast).with(
      agente.pubsub_token, hash_including(event: 'voice_call.incoming', data: hash_including(provider: 'waha', call_id: 'C1', direction: 'inbound'))
    )
  end

  it 'linha antes do toque: toca na hora e não guarda nada' do
    linha
    expect(jobs_do_toque).to be_empty

    described_class.perform_now('s1', evento)

    expect(ligacao).to have_attributes(status: 'ringing', conversation_id: conversation.id)
    expect(Waha::Ligacoes::ToquePendente.tirar(inbox, 'C1')).to be_nil
  end

  it 'linha gravada entre a primeira busca e a guarda: a segunda busca do próprio job a acha' do
    linha
    achar = Waha::Ligacoes::LinhaDaConversa.method(:achar)
    buscas = 0
    allow(Waha::Ligacoes::LinhaDaConversa).to receive(:achar) { |*args| (buscas += 1) == 1 ? nil : achar.call(*args) }

    described_class.perform_now('s1', evento)

    expect(ligacao).to have_attributes(status: 'ringing', conversation_id: conversation.id)
  end

  it 'toque disparado duas vezes (pelo job e pela linha) cria e toca uma vez só' do
    described_class.perform_now('s1', evento)
    linha
    described_class.perform_now('s1', evento)

    expect { perform_enqueued_jobs(only: described_class) }.not_to change(Call, :count)
    expect(Call.waha.where(provider_call_id: 'C1').count).to eq(1)
  end

  it 'a linha que chega depois do fim da ligação não faz tocar no painel' do
    described_class.perform_now('s1', evento)
    described_class.perform_now('s1', evento.merge('status' => 'no_answer', 'reason' => 'caller_cancelled'))
    linha

    expect { perform_enqueued_jobs(only: described_class) }.not_to change(Call, :count)
  end

  it 'o desfecho escondido da ligação não dispara o toque guardado' do
    described_class.perform_now('s1', evento)

    linha(Waha::RichNative::Inbound::HIDDEN_KEY => true)

    expect(jobs_do_toque).to be_empty
  end

  it 'aceita o job agendado pela versão anterior, que ainda traz a tentativa' do
    linha

    described_class.perform_now('s1', evento, 1)

    expect(ligacao).to be_present
  end
end
