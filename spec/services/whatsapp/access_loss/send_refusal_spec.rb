require 'rails_helper'

# #3980: a Meta recusa o envio na hora. O código fica junto do erro, e a recusa por perda de conexão confere a saúde do
# número sem esperar a checagem de 6 h.
RSpec.describe Whatsapp::AccessLoss::SendRefusal do
  include ActiveJob::TestHelper

  let(:channel) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).tap do |record|
      record.update!(provider_config: { 'api_key' => 'token', 'phone_number_id' => 'pnid', 'business_account_id' => 'waba',
                                        'source' => 'embedded_signup' })
    end
  end
  let(:conversation) { create(:conversation, inbox: channel.inbox, account: channel.account) }
  let(:message) { create(:message, conversation: conversation, account: channel.account, message_type: :outgoing, content: 'oi') }
  let(:service) { Whatsapp::Providers::WhatsappCloudService.new(whatsapp_channel: channel) }
  let(:json) { { 'Content-Type' => 'application/json' } }

  after do
    channel.reauthorized!
    Redis::Alfred.delete(format(described_class::CONFERINDO, channel_id: channel.id))
    Redis::Alfred.delete(format(Whatsapp::AccessLoss::HealthCheck::RELENDO, channel_id: channel.id))
  end

  def recusar(erro, mensagem = message)
    stub_request(:post, %r{graph\.facebook\.com/.*/pnid/messages}).to_return(status: 400, headers: json, body: { error: erro }.to_json)
    service.send_message('5511900000000', mensagem)
  end

  def saude(status)
    stub_request(:get, 'https://graph.facebook.com/v24.0/pnid').with(query: hash_including({}))
                                                               .to_return(status: 200, headers: json, body: { id: 'pnid', status: status }.to_json)
    stub_request(:get, 'https://graph.facebook.com/v24.0/waba').with(query: hash_including({}))
                                                               .to_return(status: 200, headers: json, body: { id: 'waba' }.to_json)
  end

  describe 'o código junto do erro' do
    it 'guarda código e subcódigo na perda de acesso' do
      recusar({ message: 'Unsupported post request.', code: 100, error_subcode: 33 })

      expect(message.reload).to be_failed
      expect(message.external_error).to eq('(#100/33) Unsupported post request.')
    end

    it 'guarda só o código nos outros erros' do
      recusar({ message: 'Error validating access token', code: 190, error_subcode: 463 })

      expect(message.reload.external_error).to eq('(#190) Error validating access token')
    end

    it 'vale também para o pedido de contato, que tem serviço próprio' do
      stub_request(:post, %r{graph\.facebook\.com/.*/pnid/messages})
        .to_return(status: 400, headers: json, body: { error: { message: 'Unsupported post request.', code: 100, error_subcode: 33 } }.to_json)

      expect { Whatsapp::Providers::WhatsappCloudContactInfoRequestService.perform(channel, '5511900000000', message) }
        .to have_enqueued_job(Channels::Whatsapp::HealthSyncJob).with(channel)
      expect(message.reload.external_error).to eq('(#100/33) Unsupported post request.')
    end

    it 'não repete o código que a Meta já escreveu' do
      recusar({ message: '(#133010) Account not registered', code: 133_010 })

      expect(message.reload.external_error).to eq('(#133010) Account not registered')
    end
  end

  describe 'a conferência da conexão' do
    it 'recusa por perda de conexão pede a checagem, uma por vez, e conta um sinal só' do
      expect do
        3.times { recusar({ message: '(#133010) Account not registered', code: 133_010 }) }
      end.to have_enqueued_job(Channels::Whatsapp::HealthSyncJob).with(channel).exactly(:once)

      expect(channel.authorization_error_count).to eq(1)
      expect(channel.reauthorization_required?).to be(false)
    end

    it 'fila fora do ar solta a trava: a próxima recusa pede a checagem, e a mensagem segue como falha' do
      allow(Channels::Whatsapp::HealthSyncJob).to receive(:perform_later).and_raise(Redis::CannotConnectError)
      recusar({ message: '(#133010) Account not registered', code: 133_010 })
      expect(message.reload).to be_failed

      allow(Channels::Whatsapp::HealthSyncJob).to receive(:perform_later).and_call_original
      expect { recusar({ message: '(#133010) Account not registered', code: 133_010 }) }
        .to have_enqueued_job(Channels::Whatsapp::HealthSyncJob).with(channel)
    end

    it 'outra recusa não pede checagem nem conta' do
      expect { recusar({ message: '(#131009) Parameter value is not valid', code: 131_009 }) }
        .not_to have_enqueued_job(Channels::Whatsapp::HealthSyncJob)

      expect(channel.authorization_error_count).to eq(0)
    end

    it 'número fora do ar na checagem confirma a queda: a caixa pede reconexão' do
      saude('DISCONNECTED')

      perform_enqueued_jobs(only: Channels::Whatsapp::HealthSyncJob) do
        recusar({ message: '(#133010) Account not registered', code: 133_010 })
      end

      expect(channel.reauthorization_required?).to be(true)
    end

    it 'número conectado na checagem zera a contagem: erro passageiro não marca a caixa' do
      saude('CONNECTED')

      perform_enqueued_jobs(only: Channels::Whatsapp::HealthSyncJob) do
        recusar({ message: '(#133010) Account not registered', code: 133_010 })
      end

      expect(channel.reauthorization_required?).to be(false)
      expect(channel.authorization_error_count).to eq(0)
    end
  end
end
