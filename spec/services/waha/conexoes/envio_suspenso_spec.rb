require 'rails_helper'

# #3326 — resposta escrita no painel enquanto um membro reconecta, com o conector desligado: fica como não enviada, com o
# motivo, e nunca sai pelo celular errado. A mensagem passa pelo evento e pelo webhook da caixa; só a chamada é simulada.
describe Waha::Conexoes::EnvioSuspenso do
  include_context 'with motor do whatsapp'

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:atendente) { create(:user, account: account, role: :administrator) }
  let(:caixa) { caixa_waha(account) }
  let(:conversa) { create(:conversation, account: account, inbox: caixa) }
  let(:motivo) { I18n.t('waha.conexao.envio_suspenso', locale: :pt_BR) }
  let(:saidas) { [] }

  before { allow(Webhooks::Trigger).to receive(:execute) { |_url, payload, *| saidas << payload } }

  after { Current.reset }

  def escrever(texto, **params)
    perform_enqueued_jobs(only: [EventDispatcherJob, WebhookJob]) do
      Messages::MessageBuilder.new(atendente, conversa, { content: texto, private: false, **params }).perform
    end
    conversa.messages.reorder(id: :desc).first
  end

  def enviadas
    saidas.select { |payload| payload[:event] == 'message_created' }.pluck(:content)
  end

  it 'com o conector desligado, não sai e diz por quê; com ele ligado, sai' do
    conexao = Waha::Conexao.aberta_da(caixa)
    conexao.update!(conector_desligado_em: Time.current)
    expect(escrever('Bom dia')).to have_attributes(status: 'failed', external_error: motivo)
    expect(enviadas).to be_empty

    conexao.update!(conector_desligado_em: nil)
    expect(escrever('Bom dia de novo')).to have_attributes(status: 'sent', external_error: nil)
    expect(enviadas).to eq(['Bom dia de novo'])
  end

  it 'nota interna, recebida e o que saiu pelo celular ficam como estão' do
    Waha::Conexao.aberta_da(caixa).update!(conector_desligado_em: Time.current)
    expect(escrever('Só para a equipe', private: true).status).to eq('sent')

    recebida = create(:message, account: account, inbox: caixa, conversation: conversa, message_type: :incoming)
    do_celular = create(:message, account: account, inbox: caixa, conversation: conversa, message_type: :outgoing,
                                  content_attributes: { external_echo: true })
    [recebida, do_celular].each do |message|
      WebhookJob.perform_now(caixa.channel.webhook_url, message.webhook_data.merge(event: 'message_created'), :api_inbox_webhook)
    end

    expect([recebida, do_celular].map { |message| message.reload.status }).to eq(%w[sent sent])
  end

  # O reenvio chega ao conector como atualização da mensagem.
  describe 'reenvio', type: :request do
    let(:conexao) { Waha::Conexao.aberta_da(caixa) }
    let(:mensagem) { escrever('Bom dia') }

    before { conexao.update!(conector_desligado_em: Time.current) }

    def reenviar
      perform_enqueued_jobs(only: [EventDispatcherJob, WebhookJob]) do
        post "/api/v1/accounts/#{account.id}/conversations/#{conversa.display_id}/messages/#{mensagem.id}/retry",
             headers: atendente.create_new_auth_token, as: :json
      end
    end

    def atualizacoes
      saidas.select { |payload| payload[:event] == 'message_updated' }
    end

    it 'antes de conectar: responde com o motivo, e ela continua como não enviada' do
      reenviar

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to eq(motivo)
      expect(mensagem.reload).to have_attributes(status: 'failed', external_error: motivo)
      expect(saidas.select { |payload| payload[:event].start_with?('message_') }).to be_empty
    end

    it 'depois de conectar: sai num pedido só, do jeito que o conector lê como reenvio' do
      mensagem
      conexao.update!(conector_desligado_em: nil)
      reenviar

      expect(response).to have_http_status(:success)
      expect(mensagem.reload).to have_attributes(status: 'sent', external_error: nil)
      expect(atualizacoes.pluck(:content)).to eq(['Bom dia'])
      expect(Waha::OperacaoInterna.evento_lido?(atualizacoes.sole.with_indifferent_access)).to be(true)
    end

    it 'o conector desligou entre o reenvio e a entrega: volta a não enviada; a que já saiu fica como está' do
      reenviada, entregue, traduzida = %w[sent delivered sent].map do |status|
        create(:message, account: account, inbox: caixa, conversation: conversa, message_type: :outgoing, status: status)
      end
      { reenviada => { external_error: nil }, entregue => { external_error: nil }, traduzida => { translations: { pt: 'x' } } }
        .each do |message, atributos|
          payload = message.webhook_data.merge(event: 'message_updated', content_attributes: atributos)
          WebhookJob.perform_now(caixa.channel.webhook_url, payload, :api_inbox_webhook)
        end

      expect([reenviada, entregue, traduzida].map { |message| message.reload.status }).to eq(%w[failed delivered sent])
    end
  end

  it 'os outros webhooks e as outras caixas não mudam' do
    Waha::Conexao.aberta_da(caixa).update!(conector_desligado_em: Time.current)
    outra = create(:channel_api, account: account).inbox
    WebhookJob.perform_now('https://cliente.example', { event: 'message_created', inbox: { id: caixa.id } }, :account_webhook)
    WebhookJob.perform_now('https://outra.example', { event: 'message_created', inbox: { id: outra.id } }, :api_inbox_webhook)

    expect(saidas.size).to eq(2)
  end

  it 'fica por dentro da verificação de origem e por fora do que fala com o motor antes do envio' do
    ordem = WebhookJob.ancestors

    expect(ordem.index(Waha::VerificacaoDeOrigem)).to be < ordem.index(described_class)
    expect(ordem.index(described_class)).to be < ordem.index(Waha::AgendaNoWebhook)
  end

  it 'a reação também espera, e o número não é oferecido para o resumo dos anúncios' do
    Waha::Conexao.aberta_da(caixa).update!(conector_desligado_em: Time.current)
    message = create(:message, account: account, inbox: caixa, conversation: conversa, message_type: :incoming, source_id: 'ABC')

    expect { ConversaCanal::ReacaoNoWaha.new(message: message).validar! }.to raise_error(ConversaCanal::ReacaoDoAtendente::Recusa)
    expect(Crm::MetaAds::WhatsappReport::Origins.new(account).list).to be_empty
  end
end
