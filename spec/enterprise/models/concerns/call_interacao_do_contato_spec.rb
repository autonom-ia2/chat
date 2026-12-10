require 'rails_helper'

# #3637: a ligação FEITA conta como a última interação do cliente só quando ele atende. A recebida segue pela linha dela
# na conversa (Message#update_contact_activity), como antes.
RSpec.describe Concerns::CallInteracaoDoContato do
  let(:conversation) { create(:conversation) }
  let(:contact) { conversation.contact }
  let(:antes) { 3.days.ago.change(usec: 0) }

  before { contact.update!(last_activity_at: antes) }

  def ligacao(direcao)
    create(:call, conversation: conversation, provider: :waha, direction: direcao, status: 'ringing')
  end

  it 'feita e atendida: o início da ligação é a última interação do cliente' do
    call = ligacao(:outgoing)

    freeze_time do
      call.update!(status: 'in_progress', started_at: Time.current)

      expect(contact.reload.last_activity_at).to eq(Time.current)
    end
  end

  it 'feita, concluída com duração sem o aviso do início: também conta' do
    call = ligacao(:outgoing)

    call.update!(status: 'completed', duration_seconds: 42)

    expect(contact.reload.last_activity_at).to be > antes
  end

  it 'feita e não atendida: não conta' do
    call = ligacao(:outgoing)

    call.update!(status: 'no_answer', end_reason: 'ringing_timeout')
    call.update!(status: 'completed', duration_seconds: 0)

    expect(contact.reload.last_activity_at).to eq(antes)
  end

  it 'o fim da ligação atendida não carimba de novo' do
    call = ligacao(:outgoing)
    call.update!(status: 'in_progress', started_at: 1.minute.ago)
    carimbo = contact.reload.last_activity_at

    travel 2.minutes do
      call.update!(status: 'completed', duration_seconds: 120)
    end

    expect(contact.reload.last_activity_at).to eq(carimbo)
  end

  it 'recebida: o registro da ligação não mexe no carimbo (quem conta é a linha dela na conversa)' do
    call = ligacao(:incoming)

    call.update!(status: 'in_progress', started_at: Time.current)

    expect(contact.reload.last_activity_at).to eq(antes)
  end
end
