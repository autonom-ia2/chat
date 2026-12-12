require 'rails_helper'

# #3759: o cartão da ligação da API oficial é mensagem do cliente e põe a conversa em "Esperando há…"; atendida, a
# espera acaba, como numa resposta.
RSpec.describe Concerns::CallAtendidaNaoEspera do
  let(:conversation) { create(:conversation) }
  let(:esperando) { 6.minutes.ago.change(usec: 0) }

  before { conversation.update!(waiting_since: esperando) }

  def ligacao(provider: :whatsapp, direction: :incoming)
    create(:call, conversation: conversation, provider: provider, direction: direction, status: 'ringing')
  end

  it 'atendida pela pessoa no painel: a espera acaba' do
    ligacao.update!(status: 'in_progress', started_at: Time.current)

    expect(conversation.reload.waiting_since).to be_nil
  end

  it 'atendida pela agente de IA pela porta: a espera acaba' do
    ligacao.update!(status: 'in_progress', started_at: Time.current, meta: { 'agente_ia' => 7 })

    expect(conversation.reload.waiting_since).to be_nil
  end

  it 'a agente atende enquanto a conversa aguarda uma pessoa: a espera continua' do
    conversation.update!(additional_attributes: { 'bot_handoff_waiting_since' => esperando.iso8601 })

    ligacao.update!(status: 'in_progress', started_at: Time.current, meta: { 'agente_ia' => 7 })

    expect(conversation.reload.waiting_since).to eq(esperando)
  end

  it 'perdida, ou da WAHA (linha de atividade, não espera): nada muda' do
    ligacao.update!(status: 'no_answer')
    ligacao(provider: :waha).update!(status: 'in_progress', started_at: Time.current)

    expect(conversation.reload.waiting_since).to eq(esperando)
  end
end
