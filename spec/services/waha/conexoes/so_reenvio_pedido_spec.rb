require 'rails_helper'

# #3373 — "tentar de novo" numa caixa WAHA: o conector recebe o pedido uma vez, com o texto, o anexo e a citação, e nenhuma
# outra atualização vira pedido de envio. Passa pela rota, pelos eventos e pelo webhook da caixa; só a chamada HTTP é simulada.
describe Waha::Conexoes::SoReenvioPedido, :aggregate_failures, type: :request do
  include_context 'with motor do whatsapp'

  let(:account) { create(:account) }
  let(:atendente) { create(:user, account: account, role: :administrator) }
  let(:caixa) { caixa_waha(account) }
  let(:conversa) { create(:conversation, account: account, inbox: caixa) }
  let(:citada) { create(:message, account: account, inbox: caixa, conversation: conversa, content: 'Qual o valor?', source_id: 'WA1') }
  let(:saidas) { [] }

  # Como nas contas de produção: com a mensagem rica e a cara do canal ligadas, as duas que também filtram atualizações.
  before do
    account.enable_features!(Waha::RichNative::FLAG, ConversaCanal::Pele::FLAG)
    guardar_saidas
  end

  after { Current.reset }

  def guardar_saidas
    allow(Webhooks::Trigger).to receive(:execute) { |url, payload, tipo, **| saidas << [url, tipo, JSON.parse(payload.to_json)] }
  end

  def falhou(*traits, inbox: caixa, conversation: conversa, atributos: {}, **campos)
    create(:message, *traits, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, status: :failed,
                              sender: atendente, content: 'São R$ 100', **campos,
                              content_attributes: { external_error: 'tempo esgotado', **atributos })
  end

  def entregar(&)
    perform_enqueued_jobs(only: [EventDispatcherJob, WebhookJob], &)
  end

  def reenviar(mensagem)
    entregar do
      post "/api/v1/accounts/#{account.id}/conversations/#{mensagem.conversation.display_id}/messages/#{mensagem.id}/retry",
           headers: atendente.create_new_auth_token, as: :json
    end
    expect(response).to have_http_status(:success)
  end

  def atualizacoes(tipo: :api_inbox_webhook)
    saidas.select { |_url, de, payload| de == tipo && payload['event'] == 'message_updated' }.map(&:last)
  end

  # A leitura do conector: `message_updated` com a chave `external_error`, nula ou preenchida.
  def pedidos
    atualizacoes.select { |payload| payload['content_attributes'].key?('external_error') }
  end

  it 'o conector recebe um pedido só, com o corpo da mensagem e a citação' do
    mensagem = falhou(atributos: { in_reply_to: citada.id })

    reenviar(mensagem)

    expect(atualizacoes.size).to eq(1)
    expect(saidas.map(&:first).uniq).to eq([caixa.channel.webhook_url])
    # O resumo da conversa muda sozinho (última atividade, última mensagem). Dele o conector usa só o id e o contato.
    esperado = JSON.parse(mensagem.reload.webhook_data.merge(event: 'message_updated').to_json)
    expect(atualizacoes.sole.except('conversation')).to eq(esperado.except('conversation'))
    expect(atualizacoes.sole['conversation']['id']).to eq(esperado['conversation']['id'])
    expect(atualizacoes.sole.dig('conversation', 'meta', 'sender', 'id')).to eq(conversa.contact_id)
    expect(atualizacoes.sole).to include(
      'event' => 'message_updated', 'id' => mensagem.id, 'message_type' => 'outgoing', 'private' => false, 'content_type' => 'text',
      'content' => 'São R$ 100',
      'content_attributes' => { 'in_reply_to' => citada.id, 'in_reply_to_external_id' => 'WA1', 'external_error' => nil }
    )
    expect(mensagem).to have_attributes(status: 'sent', external_error: nil)
  end

  it 'com anexo, o pedido leva o arquivo' do
    mensagem = falhou(:with_attachment, content: nil)

    reenviar(mensagem)

    expect(pedidos.sole['attachments'].pluck('file_type')).to eq(['image'])
    expect(pedidos.sole['attachments'].sole['data_url']).to be_present
  end

  it 'com formato rico, o pedido leva o texto completo' do
    opcoes = { type: 'options', header: 'Horários', options: [{ id: 'm', title: 'Manhã' }, { id: 't', title: 'Tarde' }] }
    mensagem = falhou(content: 'Qual horário?', atributos: { rich_message: opcoes })

    reenviar(mensagem)

    expect(pedidos.sole['content']).to eq("Qual horário?\n\n1. Manhã\n2. Tarde")
  end

  it 'dois toques seguidos pedem uma vez só' do
    mensagem = falhou

    2.times { reenviar(mensagem) }

    expect(pedidos.size).to eq(1)
  end

  it 'se a entrega falha de novo, volta a não enviada, e outro toque pede de novo' do
    mensagem = falhou
    allow(Webhooks::Trigger).to receive(:execute).and_call_original
    allow(SafeFetch).to receive(:fetch).and_raise(SafeFetch::FetchError, 'sem resposta')

    reenviar(mensagem)
    expect(mensagem.reload).to have_attributes(status: 'failed', external_error: I18n.t('waha.send_failed.other', locale: account.locale))

    guardar_saidas
    reenviar(mensagem)
    expect(pedidos.size).to eq(1)
    expect(mensagem.reload.status).to eq('sent')
  end

  describe 'depois do reenvio' do
    let(:mensagem) { falhou.tap { |falha| reenviar(falha) }.reload }

    before do
      mensagem
      saidas.clear
    end

    it 'entregue e lida não viram pedido de envio' do
      entregar { %w[delivered read].each { |status| Messages::StatusUpdateService.new(mensagem, status).perform } }

      expect(mensagem.reload.status).to eq('read')
      expect(atualizacoes.size).to eq(2)
      expect(pedidos).to be_empty
    end

    it 'a tradução e o aviso da transcrição do áudio também não' do
      entregar do
        mensagem.update!(translations: { en: 'It is R$ 100' })
        mensagem.reload.send_update_event
      end

      expect(atualizacoes.size).to eq(2)
      expect(pedidos).to be_empty
      expect(atualizacoes.first['content_attributes']['translations']).to eq('en' => 'It is R$ 100')
    end

    it 'o webhook da conta recebe a atualização inteira, como antes' do
      create(:webhook, account: account, url: 'https://conta.example/hook', subscriptions: ['message_updated'])

      entregar { Messages::StatusUpdateService.new(mensagem, 'delivered').perform }

      expect(atualizacoes(tipo: :account_webhook).sole['content_attributes']).to have_key('external_error')
    end
  end

  it 'a lida de uma mensagem que estava como não enviada não vira pedido: ela chegou' do
    mensagem = falhou

    entregar { Messages::StatusUpdateService.new(mensagem, 'read').perform }

    expect(atualizacoes.size).to eq(1)
    expect(pedidos).to be_empty
    expect(mensagem.reload).to have_attributes(status: 'read', external_error: nil)
  end

  it 'o aviso da falha e a mensagem apagada seguem como antes' do
    mensagem = create(:message, account: account, inbox: caixa, conversation: conversa, message_type: :outgoing, sender: atendente)
    entregar { Messages::StatusUpdateService.new(mensagem, 'failed', 'tempo esgotado').perform }
    expect(pedidos.sole['content_attributes']['external_error']).to eq('tempo esgotado')

    saidas.clear
    entregar do
      delete "/api/v1/accounts/#{account.id}/conversations/#{conversa.display_id}/messages/#{mensagem.id}",
             headers: atendente.create_new_auth_token, as: :json
    end
    expect(atualizacoes.sole['content_attributes']).to eq('deleted' => true)
  end

  # #3464: a falha que o próprio conector avisou (caixa desconectada) não volta a ele como pedido de reenvio.
  it 'a falha que o conector avisou não vira pedido; Enviar de novo pede uma vez' do
    mensagem = create(:message, account: account, inbox: caixa, conversation: conversa, message_type: :outgoing, sender: atendente,
                                content: 'São R$ 100')

    entregar { Waha::NotaDeEnvio.marcar_nao_enviada(mensagem, 'O WhatsApp desta caixa está desconectado.') }

    expect(atualizacoes.size).to eq(1)
    expect(pedidos).to be_empty
    expect(mensagem.reload).to have_attributes(status: 'failed', external_error: 'O WhatsApp desta caixa está desconectado.')

    saidas.clear
    reenviar(mensagem)
    expect(pedidos.sole['content_attributes']).to eq('external_error' => nil)
    expect(mensagem.reload.content_attributes).not_to have_key(Waha::NotaDeEnvio::MARCA)
  end

  it 'com formato rico, que guarda os atributos no reenvio, a marca sai e o pedido chega' do
    opcoes = { type: 'options', header: 'Horários', options: [{ id: 'm', title: 'Manhã' }, { id: 't', title: 'Tarde' }] }
    mensagem = falhou(content: 'Qual horário?', atributos: { rich_message: opcoes })
    # A marca só é gravada por dentro (Waha::NotaDeEnvio), numa atualização: na criação, o ContractGuard a tira.
    mensagem.update!(content_attributes: mensagem.content_attributes.merge(Waha::NotaDeEnvio::MARCA => true))

    reenviar(mensagem)

    expect(pedidos.sole['content_attributes']).to include('external_error' => nil)
    expect(pedidos.sole['content_attributes']).not_to have_key(Waha::NotaDeEnvio::MARCA)
  end

  it 'a caixa API que não é WAHA não muda: nem o reenvio, nem a atualização seguinte' do
    api = create(:channel_api, account: account, webhook_url: 'https://ponte.example/hook')
    outra = create(:conversation, account: account, inbox: api.inbox)
    origem = create(:message, account: account, inbox: api.inbox, conversation: outra)
    mensagem = falhou(inbox: api.inbox, conversation: outra, atributos: { in_reply_to: origem.id })

    reenviar(mensagem)
    expect(atualizacoes.sole['content_attributes']).to eq({})

    saidas.clear
    mensagem.reload.update!(content_attributes: { external_error: nil })
    entregar { Messages::StatusUpdateService.new(mensagem, 'read').perform }
    expect(atualizacoes.sole['content_attributes']).to eq('external_error' => nil)
  end
end
