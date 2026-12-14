require 'rails_helper'

# #3759: o cartão da ligação da API oficial é mensagem do cliente e põe a conversa em "Esperando há…"; atendida, a
# espera acaba, como numa resposta.
RSpec.describe Concerns::CallAtendidaNaoEspera do
  let(:conversation) { create(:conversation) }
  let(:esperando) { 6.minutes.ago.change(usec: 0) }
  let(:pessoa) { create(:user, account: conversation.account) }

  before { conversation.update!(waiting_since: esperando) }

  def ligacao(provider: :whatsapp)
    create(:call, conversation: conversation, provider: provider, direction: :incoming, status: 'ringing')
  end

  def pela_agente(call)
    call.update!(status: 'in_progress', started_at: Time.current, meta: { 'agente_ia' => 7 })
    call
  end

  it 'a pessoa atende no painel: a espera acaba na hora' do
    ligacao.update!(status: 'in_progress', started_at: Time.current, accepted_by_agent_id: pessoa.id)

    expect(conversation.reload.waiting_since).to be_nil
  end

  it 'a agente de IA atende pela porta: a espera acaba quando a ligação termina com conversa' do
    call = pela_agente(ligacao)
    expect(conversation.reload.waiting_since).to eq(esperando)

    call.update!(status: 'completed', duration_seconds: 90)

    expect(conversation.reload.waiting_since).to be_nil
  end

  it 'o encerramento recarrega a ligação antes do commit (o resumo): a espera acaba mesmo assim' do
    call = pela_agente(ligacao)

    call.transaction do
      call.update!(status: 'completed', duration_seconds: 90)
      call.reload
    end

    expect(conversation.reload.waiting_since).to be_nil
  end

  it 'a mensagem do cliente depois da ligação abre uma espera que a ligação já encerrada não apaga' do
    call = pela_agente(ligacao)
    call.update!(status: 'completed', duration_seconds: 90, meta: call.meta.merge('ended_at' => 1.minute.ago.to_i))
    depois = Time.current.change(usec: 0)
    conversation.update!(waiting_since: depois)

    call.update!(meta: call.meta.merge('gravacao' => 'pronta'))

    expect(conversation.reload.waiting_since).to eq(depois)
  end

  it 'a agente marca a ligação em curso, mas o áudio não abre: a espera continua' do
    pela_agente(ligacao).update!(status: 'no_answer')

    expect(conversation.reload.waiting_since).to eq(esperando)
  end

  it 'a agente conversa enquanto a conversa aguarda uma pessoa: a espera continua' do
    conversation.update!(additional_attributes: { 'bot_handoff_waiting_since' => esperando.iso8601 })

    pela_agente(ligacao).update!(status: 'completed', duration_seconds: 90)

    expect(conversation.reload.waiting_since).to eq(esperando)
  end

  it 'perdida, ou da WAHA (linha de atividade, não espera): nada muda' do
    ligacao.update!(status: 'no_answer')
    ligacao(provider: :waha).update!(status: 'completed', started_at: Time.current, duration_seconds: 30)

    expect(conversation.reload.waiting_since).to eq(esperando)
  end
end
