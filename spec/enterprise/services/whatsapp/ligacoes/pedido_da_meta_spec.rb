require 'rails_helper'

RSpec.describe Whatsapp::Ligacoes::PedidoDaMeta do
  subject(:pedido) { described_class.new(channel) }

  let(:account) { create(:account) }
  let(:channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', validate_provider_config: false, sync_templates: false)
  end
  let(:settings_url) { 'https://graph.facebook.com/v22.0/123456789/settings' }
  let(:headers) { { 'Content-Type' => 'application/json' } }
  let(:webhooks) { instance_double(Whatsapp::WebhookSetupService, register_callback: true) }

  before do
    account.enable_features!('channel_voice')
    channel.update!(provider_config: channel.provider_config.merge('calling_enabled' => false))
    allow(Whatsapp::WebhookSetupService).to receive(:new).and_return(webhooks)
  end

  def meta_responde(status, error = {})
    stub_request(:post, settings_url).to_return(status: status, headers: headers, body: { error: error }.to_json)
  end

  it 'guarda a liberação e liga as ligações' do
    meta_responde(200)

    freeze_time do
      expect(pedido.pedir).to be_nil
      expect(channel.reload.calling_request).to eq('status' => 'enabled', 'at' => Time.current.iso8601)
    end
    expect(channel.voice_enabled?).to be(true)
  end

  it 'guarda a recusa definitiva com o motivo da Meta e não pede de novo' do
    meta_responde(400, code: 100, message: '(#100) Invalid parameter', error_user_msg: 'O número não pode receber ligações')

    expect { expect(pedido.pedir).to be_a(StandardError) }.not_to have_enqueued_job(Whatsapp::Ligacoes::PedidoDaMetaJob)

    expect(channel.reload.calling_request).to include('status' => 'refused', 'reason' => 'O número não pode receber ligações',
                                                      'code' => 100, 'attempt' => 1)
    expect(channel.calling_request).not_to have_key('retry_at')
    expect(channel.voice_enabled?).to be(false)
  end

  it 'não guarda a frase técnica da Meta como motivo' do
    meta_responde(400, code: 100, message: '(#100) Invalid parameter')

    pedido.pedir

    expect(channel.reload.calling_request).to include('status' => 'refused', 'code' => 100)
    expect(channel.calling_request).not_to have_key('reason')
  end

  it 'pede de novo sozinho quando a Meta recusa por limite de pedidos' do
    meta_responde(400, code: 80_007, error_user_msg: 'Limite atingido')

    freeze_time do
      retry_at = 5.minutes.from_now.iso8601
      expect { pedido.pedir }.to have_enqueued_job(Whatsapp::Ligacoes::PedidoDaMetaJob)
        .with(channel.id, 2, retry_at).at(5.minutes.from_now)
      expect(channel.reload.calling_request).to include('status' => 'refused', 'retry_at' => retry_at)
    end
  end

  it 'conta a Meta fora do ar (5xx) como sem resposta e pede de novo' do
    meta_responde(503)

    expect { pedido.pedir }.to have_enqueued_job(Whatsapp::Ligacoes::PedidoDaMetaJob)
    expect(channel.reload.calling_request).to include('status' => 'no_answer', 'attempt' => 1)
  end

  it 'conta o tempo esgotado como sem resposta e pede de novo' do
    stub_request(:post, settings_url).to_timeout

    expect { pedido.pedir }.to have_enqueued_job(Whatsapp::Ligacoes::PedidoDaMetaJob)
    expect(channel.reload.calling_request['status']).to eq('no_answer')
  end

  it 'para depois da última espera e deixa a recusa na tela' do
    meta_responde(503)

    expect { pedido.pedir(tentativa: described_class::ESPERAS.size + 1) }.not_to have_enqueued_job(Whatsapp::Ligacoes::PedidoDaMetaJob)
    expect(channel.reload.calling_request).to include('status' => 'no_answer', 'attempt' => 4)
    expect(channel.calling_request).not_to have_key('retry_at')
  end

  it 'guarda a falha do nosso lado sem pedir de novo' do
    meta_responde(200)
    allow(webhooks).to receive(:register_callback).and_raise(ArgumentError, 'WABA ID is required')

    expect { pedido.pedir }.not_to have_enqueued_job(Whatsapp::Ligacoes::PedidoDaMetaJob)
    expect(channel.reload.calling_request).to include('status' => 'failed')
    expect(channel.voice_enabled?).to be(false)
  end

  it 'não mexe no provider_config ao guardar a recusa' do
    meta_responde(400, code: 100)
    antes = channel.reload.provider_config

    pedido.pedir

    expect(channel.reload.provider_config).to eq(antes)
  end

  it 'conta a Meta fora do ar ao aplicar o horário como sem resposta, e pede de novo' do
    channel.update!(provider_config: channel.provider_config.merge('business_hours_calls_enabled' => true))
    channel.inbox.update!(working_hours_enabled: true)
    stub_request(:get, settings_url).to_return(status: 503, headers: headers, body: '{}')

    expect { expect(pedido.pedir).to be_a(ActiveRecord::RecordInvalid) }.to have_enqueued_job(Whatsapp::Ligacoes::PedidoDaMetaJob)
    expect(channel.reload.calling_request['status']).to eq('no_answer')
  end

  it 'guarda o horário fechado todos os dias como falha do nosso lado, sem pedir de novo' do
    channel.update!(provider_config: channel.provider_config.merge('business_hours_calls_enabled' => true))
    channel.inbox.update!(working_hours_enabled: true)
    channel.inbox.working_hours.update_all(closed_all_day: true) # rubocop:disable Rails/SkipsModelValidations

    expect { pedido.pedir }.not_to have_enqueued_job(Whatsapp::Ligacoes::PedidoDaMetaJob)
    expect(channel.reload.calling_request['status']).to eq('failed')
  end

  it 'não pede quando a tentativa marcada perdeu a vez' do
    channel.update!(calling_request: { 'status' => 'no_answer', 'retry_at' => 1.hour.from_now.iso8601 })

    expect(pedido.pedir(tentativa: 2, retry_at: 5.minutes.ago.iso8601)).to be_nil
    expect(a_request(:post, settings_url)).not_to have_been_made
    expect(channel.reload.calling_request['status']).to eq('no_answer')
  end

  it 'renova a lista de caixas do painel depois de guardar' do
    meta_responde(400, code: 100)
    allow(Rails.configuration.dispatcher).to receive(:dispatch).and_call_original

    pedido.pedir

    expect(Rails.configuration.dispatcher).to have_received(:dispatch)
      .with(Events::Types::ACCOUNT_CACHE_INVALIDATED, anything, hash_including(account: account))
  end

  it 'desliga as ligações e esquece o pedido' do
    channel.update!(provider_config: channel.provider_config.merge('calling_enabled' => true),
                    calling_request: { 'status' => 'no_answer', 'retry_at' => 1.hour.from_now.iso8601 })

    pedido.desligar

    expect(channel.reload.calling_request).to eq({})
    expect(channel.voice_enabled?).to be(false)
  end

  it 'esquece o pedido' do
    channel.update!(calling_request: { 'status' => 'refused', 'retry_at' => 1.hour.from_now.iso8601 })

    pedido.esquecer

    expect(channel.reload.calling_request).to eq({})
  end
end
