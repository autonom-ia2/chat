require 'rails_helper'

# #3637, item 4 — o webhook opcional "Resumo da ligação pronto" (`call_summary_ready`), decisão do Rodrigo em
# 10/12/2026: só o webhook da conta que marcou o evento recebe; leva a conversa, quem atendeu, a duração e o resumo; o
# nome e o telefone do contato só com "incluir dados do contato"; nunca as falas, a transcrição nem a gravação. A caixa
# API (o conector WAHA) e os outros webhooks não recebem nada.
RSpec.describe Waha::Ligacoes::WebhookDoResumo do
  let(:account) { create(:account) }
  let(:channel) do
    create(:channel_api, account: account, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true })
  end
  let(:inbox) { channel.inbox }
  let(:contact) { create(:contact, account: account, name: 'Carla', phone_number: '+5511987654321') }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact) }
  let(:marina) { create(:user, account: account, role: :agent, name: 'Marina') }
  let(:falas) { [{ 't' => 0, 'lado' => 'cliente', 'texto' => 'Meu CPF é 123.456.789-00' }] }
  let(:call) do
    create(:call, account: account, inbox: inbox, conversation: conversation, contact: contact, provider: :waha,
                  provider_call_id: 'C1', direction: :incoming, status: 'completed', accepted_by_agent: marina,
                  started_at: Time.zone.parse('2026-12-10 13:00:00 UTC'), duration_seconds: 185,
                  transcript: 'Cliente: Meu CPF é 123.456.789-00',
                  meta: { 'falas' => falas, 'gravacao' => { 'guardada_em' => 1 },
                          'resumo' => { 'estado' => 'pronto', 'quis' => 'Cotar seguro auto', 'combinado' => 'Enviar a proposta amanhã' } })
  end

  def avisar
    evento = Events::Base.new('ligacao.encerrada_com_resumo', Time.zone.now, call: call)
    WebhookListener.instance.ligacao_encerrada_com_resumo(evento)
  end

  def entregas
    entregues = []
    allow(WebhookJob).to receive(:perform_later) { |*argumentos, **opcoes| entregues << [argumentos, opcoes] }
    avisar
    entregues
  end

  it 'aceita o evento na assinatura do webhook' do
    expect(build(:webhook, account: account, subscriptions: ['call_summary_ready'])).to be_valid
  end

  it 'o webhook da conta que marcou recebe a conversa, quem atendeu, a duração e o resumo; sem nome e telefone' do
    webhook = create(:webhook, account: account, url: 'https://integracao.example/ligacoes', subscriptions: ['call_summary_ready'])

    (url, payload, tipo), opcoes = entregas.sole

    expect([url, tipo]).to eq([webhook.url, :account_webhook])
    expect(opcoes).to include(secret: webhook.secret)
    expect(payload).to include(event: 'call_summary_ready', conversation: { id: conversation.display_id },
                               contact: { id: contact.id }, inbox: { id: inbox.id, name: inbox.name })
    expect(payload[:call]).to include(id: call.id, direction: 'inbound', status: 'completed', duration_seconds: 185,
                                      answered_by: [{ type: 'user', id: marina.id, name: 'Marina' }],
                                      summary: { wanted: 'Cotar seguro auto', agreed: 'Enviar a proposta amanhã' })
  end

  # #3748 (B2): o motivo de a empresa ter ligado não vai como o que o cliente quis.
  it 'a ligação feita pela empresa leva o motivo em reason, com wanted vazio' do
    create(:webhook, account: account, url: 'https://integracao.example/ligacoes', subscriptions: ['call_summary_ready'])
    call.update!(meta: call.meta.merge('resumo' => call.meta['resumo'].merge('quis' => 'Confirmar a visita', 'motivo' => true)))

    (_url, payload, _tipo), _opcoes = entregas.sole
    expect(payload[:call][:summary]).to eq(wanted: nil, reason: 'Confirmar a visita', agreed: 'Enviar a proposta amanhã')
  end

  it 'nunca leva as falas, a transcrição nem a gravação' do
    create(:webhook, account: account, url: 'https://integracao.example/ligacoes', subscriptions: ['call_summary_ready'],
                     include_contact_pii: true)

    (_url, payload, _tipo), _opcoes = entregas.sole
    texto = payload.to_json

    expect(texto).not_to include('123.456.789-00', 'falas', 'transcript', 'gravacao', 'recording')
  end

  it 'com "incluir dados do contato", leva o nome e o telefone' do
    create(:webhook, account: account, url: 'https://integracao.example/ligacoes', subscriptions: ['call_summary_ready'],
                     include_contact_pii: true)

    (_url, payload, _tipo), _opcoes = entregas.sole

    expect(payload[:contact]).to eq(id: contact.id, name: 'Carla', phone_number: '+5511987654321')
  end

  it 'a ligação atendida pela agente de IA e passada para a pessoa traz as duas, na ordem' do
    bia = criar_principal(account, nome: 'Bia')
    call.update!(meta: call.meta.merge('agente_ia' => bia.id))
    create(:webhook, account: account, url: 'https://integracao.example/ligacoes', subscriptions: ['call_summary_ready'])

    (_url, payload, _tipo), _opcoes = entregas.sole

    expect(payload[:call][:answered_by]).to eq([{ type: 'ai_agent', id: bia.id, name: 'Bia' },
                                                { type: 'user', id: marina.id, name: 'Marina' }])
  end

  it 'quem não marcou o evento, a caixa API do conector e o webhook da caixa não recebem nada' do
    create(:webhook, account: account, url: 'https://integracao.example/mensagens')
    create(:webhook, account: account, url: 'https://integracao.example/caixa', inbox: inbox, webhook_type: :inbox_type,
                     subscriptions: ['call_summary_ready'])

    expect(entregas).to eq([])
  end
end
