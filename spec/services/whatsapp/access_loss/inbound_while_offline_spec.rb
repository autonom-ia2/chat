require 'rails_helper'

# #3980: número fora do ar marca a caixa, mas a mensagem que chega prova que ele voltou e não pode ser descartada.
RSpec.describe Whatsapp::AccessLoss::InboundWhileOffline do
  let(:channel) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).tap do |record|
      record.update!(provider_config: record.provider_config.merge('source' => 'embedded_signup'))
    end
  end
  let(:inativa) { Webhooks::WhatsappEventsJob.new.send(:channel_is_inactive?, channel) }

  before { channel.prompt_reauthorization! }

  after { channel.reauthorized! }

  def marcar_fora_do_ar = Redis::Alfred.set(format(Whatsapp::AccessLoss::HealthCheck::FORA_DO_AR, channel_id: channel.id), 1)

  it 'marca por número fora do ar: a mensagem entra' do
    marcar_fora_do_ar

    expect(inativa).to be(false)
  end

  it 'marca por outro motivo: segue descartando' do
    expect(inativa).to be(true)
  end

  it 'conta suspensa: segue descartando' do
    marcar_fora_do_ar
    channel.account.update!(status: :suspended)

    expect(inativa).to be(true)
  end

  it 'canal que não existe: segue descartando' do
    expect(Webhooks::WhatsappEventsJob.new.send(:channel_is_inactive?, nil)).to be(true)
  end
end
