require 'rails_helper'

# #3530 — o motivo de a agente de IA não ter atendido entra na linha da ligação sem mudar o estado dela.
describe Waha::Ligacoes::LinhaDaConversa do
  let(:channel) do
    create(:channel_api, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true })
  end
  let(:inbox) { channel.inbox }
  let(:conversation) { create(:conversation, inbox: inbox, account: inbox.account) }
  let(:motivo) { { 'ia_nao_atendeu' => { 'nome' => 'Bia', 'motivo' => 'sem_credito' } } }

  # Como o conector cria a linha: escrita interna (sem a marca, o Waha::RichNative::ContractGuard tira o resumo).
  def linha(resumo)
    mensagem = build(:message, account: inbox.account, inbox: inbox, conversation: conversation, message_type: :activity,
                               content: 'Ligação', content_attributes: { 'waha_call_summary' => resumo })
    Waha::RichNative::InternalWrite.mark!(mensagem).save!
    mensagem
  end

  it 'a ligação que o conector já deu por perdida continua perdida e ganha o motivo' do
    perdida = linha('call_id' => 'C1', 'outcome' => 'missed', 'is_video' => false, 'at' => 1)

    described_class.acrescentar!(inbox, 'C1', motivo)

    expect(perdida.reload.content_attributes['waha_call_summary'])
      .to include('outcome' => 'missed', 'ia_nao_atendeu' => { 'nome' => 'Bia', 'motivo' => 'sem_credito' })
  end

  it 'a ligação que ainda toca segue tocando com o motivo' do
    tocando = linha('call_id' => 'C1', 'outcome' => 'ringing', 'is_video' => false, 'at' => 1)

    described_class.acrescentar!(inbox, 'C1', motivo)

    expect(tocando.reload.content_attributes['waha_call_summary']).to include('outcome' => 'ringing', 'ia_nao_atendeu' => be_present)
  end
end
