require 'rails_helper'

# #3924 — a resposta ao cliente espera o motor voltar antes de virar "não enviada". Só a chamada HTTP é simulada.
describe Waha::NovaTentativa do
  include_context 'with motor do whatsapp'

  let(:account) { create(:account) }
  let(:caixa) { caixa_waha(account) }
  let(:conversa) { create(:conversation, account: account, inbox: caixa) }
  let(:url) { 'https://motor.example/webhooks/chatwoot/1' }
  let(:fora) { SafeFetch::FetchError.new('connection refused') }
  let(:entregas) { [] }

  # Cada item é a resposta do motor a uma entrega: um erro a levantar ou :ok. O último se repete.
  def motor_responde(*respostas)
    allow(SafeFetch).to receive(:fetch) do |_url, **opcoes|
      entregas << opcoes[:headers]['X-Chatwoot-Delivery']
      resposta = respostas.size > 1 ? respostas.shift : respostas.first
      raise resposta unless resposta == :ok
    end
  end

  def http(status)
    SafeFetch::HttpError.new("#{status} do motor", status: status)
  end

  def mensagem(inbox: caixa, **atributos)
    dona = inbox == caixa ? conversa : create(:conversation, account: account, inbox: inbox)
    create(:message, account: account, inbox: inbox, conversation: dona, message_type: :outgoing, content: 'Bom dia', **atributos)
  end

  # Com as novas tentativas até o fim; `uma_vez` roda só a primeira entrega e deixa a nova tentativa na fila.
  def entregar(message, uma_vez: false, event: 'message_created')
    payload = message.webhook_data.merge(event: event)
    clear_enqueued_jobs
    enfileirar = -> { WebhookJob.perform_later(url, payload, :api_inbox_webhook, delivery_id: 'entrega-1') }
    if uma_vez
      enfileirar.call
      perform_enqueued_jobs(only: WebhookJob)
    else
      perform_enqueued_jobs(only: WebhookJob, &enfileirar)
    end
    message.reload
  end

  it 'com o motor de volta dentro do prazo, entrega uma vez e não marca falha' do
    motor_responde(fora, http(502), :ok)

    expect(entregar(mensagem)).to have_attributes(status: 'sent', external_error: nil)
    expect(entregas).to eq(%w[entrega-1] * 3)
  end

  it 'sem rota para o motor (404), também espera' do
    motor_responde(http(404), :ok)

    expect(entregar(mensagem).status).to eq('sent')
    expect(entregas.size).to eq(2)
  end

  it 'com o motor fora o tempo todo, marca a falha só depois da última tentativa' do
    motor_responde(http(503))

    expect(entregar(mensagem)).to have_attributes(status: 'failed', external_error: I18n.t('waha.send_failed.other', locale: account.locale))
    expect(entregas.size).to eq(5)
  end

  it 'espera 5, 20, 45 e 60 segundos' do
    expect((1..4).map { |execucoes| described_class.espera(execucoes) }).to eq([5, 20, 45, 60].map(&:seconds))
  end

  it 'depois da última, não pede outro envio ao conector sozinha' do
    motor_responde(http(503))
    message = entregar(mensagem)

    evento = Waha::Conexoes::SoReenvioPedido.sobrando?(message, { content_attributes: [{}, message.content_attributes] })
    expect(evento).to be(true)
  end

  it 'endereço do motor que não resolve por um momento também espera' do
    allow(SafeFetch::Fetcher).to receive(:new).and_raise(SsrfFilter::UnresolvedHostname, 'sem DNS')

    expect(entregar(mensagem, uma_vez: true).status).to eq('sent')
    expect(WebhookJob).to have_been_enqueued.once
  end

  it 'a atualização que o conector não lê (o áudio que ganhou o player) não marca falha' do
    motor_responde(http(503))

    expect(entregar(mensagem, event: 'message_updated').status).to eq('sent')
    expect(entregas.size).to eq(1)
  end

  it 'editada enquanto esperava, sai com o texto novo' do
    corpos = []
    allow(SafeFetch).to receive(:fetch) do |_url, **opcoes|
      corpos << JSON.parse(opcoes[:body])['content']
      raise fora if corpos.one?
    end
    message = entregar(mensagem, uma_vez: true)
    Waha::RichNative::Edits.apply!(message, content: 'Boa tarde', author: Waha::RichNative::Edits.user_author)
    2.times { perform_enqueued_jobs(only: WebhookJob) }

    expect(corpos).to eq(['Bom dia', 'Boa tarde'])
    expect(message.reload.status).to eq('sent')
  end

  it 'a recusa do conector (4xx) falha na hora' do
    motor_responde(http(422))

    expect(entregar(mensagem).status).to eq('failed')
    expect(entregas.size).to eq(1)
  end

  it 'numa caixa de API de outro sistema, continua falhando na hora' do
    motor_responde(fora)
    outra = create(:inbox, account: account, channel: create(:channel_api, account: account))

    expect(entregar(mensagem(inbox: outra)).status).to eq('failed')
    expect(entregas.size).to eq(1)
  end

  it 'o que não vai para o cliente não é tentado de novo' do
    motor_responde(fora)
    nota = mensagem(private: true)
    recebida = create(:message, account: account, inbox: caixa, conversation: conversa, message_type: :incoming)

    expect([entregar(nota), entregar(recebida)].map(&:status)).to eq(%w[sent sent])
    expect(entregas.size).to eq(2)
  end

  it 'a mensagem apagada ou já entregue enquanto esperava não sai de novo' do
    motor_responde(fora)
    mudancas = [{ content_attributes: { deleted: true } }, { status: :delivered }]

    situacoes = mudancas.map do |mudanca|
      message = entregar(mensagem, uma_vez: true)
      message.update!(mudanca)
      expect { perform_enqueued_jobs(only: WebhookJob) }.not_to(change(entregas, :size))
      message.reload.status
    end

    expect(situacoes).to eq(%w[sent delivered])
    expect(entregas.size).to eq(2)
  end
end
