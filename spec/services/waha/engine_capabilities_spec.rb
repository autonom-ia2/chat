require 'rails_helper'

# chat#1709 (fase 2): a capacidade do motor vem do cache, que só o job do cron preenche.
RSpec.describe Waha::EngineCapabilities do
  let(:engine) { 'https://waha.example/' }
  let(:url) { 'https://waha.example/api/server/version' }
  let(:cache) { ActiveSupport::Cache::MemoryStore.new }

  around { |example| with_modified_env(WAHA_RICH_NATIVE_ENGINES: ' https://waha.example , https://outro.example/ ') { example.run } }

  before { allow(Rails).to receive(:cache).and_return(cache) }

  def version(autonomia)
    stub_request(:get, url).to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                                      body: { version: '2026.9.2', engine: 'GOWS', autonomia: autonomia }.compact.to_json)
  end

  it 'lists the engines with the trailing slash and matches the webhook by prefix, slash included' do
    expect(described_class.engines).to eq(%w[https://waha.example/ https://outro.example/])
    expect(described_class.engine_for('https://waha.example/webhooks/chatwoot/1')).to eq(engine)
    expect(described_class.engine_for('https://waha.example.evil.com/webhooks')).to be_nil
    expect(described_class.engine_for('https://waha.example')).to be_nil
    expect(with_modified_env(WAHA_RICH_NATIVE_ENGINES: '') { described_class.engine_for('https://waha.example/x') }).to be_nil
  end

  it 'is empty (text) with nothing in the cache, without asking the engine' do
    expect(described_class.types(engine)).to eq([])
    expect(described_class.types(nil)).to eq([])
    expect(a_request(:get, url)).not_to have_been_made
  end

  it 'reads what the refresh wrote; options only with list_reply' do
    version({ patch: 'c2y-rich-1', rich_native: %w[options location contact carousel], list_reply: true })
    described_class.refresh!(engine)
    expect(described_class.types(engine)).to eq(%w[options location contact])

    version({ patch: 'c2y-rich-1', rich_native: %w[options location], list_reply: false })
    described_class.refresh!(engine)
    expect(described_class.types(engine)).to eq(%w[location])

    version(nil)
    described_class.refresh!(engine)
    expect(described_class.types(engine)).to eq([])
  end

  it 'reads the connector notices apart from the actions the screen shows (#2246)' do
    expect(described_class.signals(nil)).to eq([])
    expect(described_class.signals(engine)).to eq([])

    version({ patch: 'teste', reactions: true, device_read: true, outro_aviso: true })
    described_class.refresh!(engine)
    expect(described_class.signals(engine)).to eq(%w[device_read])
    expect(described_class.actions(engine)).to eq(%w[react])

    version({ patch: 'teste', reactions: true })
    described_class.refresh!(engine)
    expect(described_class.signals(engine)).to eq([])
  end

  # #3512: a versão das ligações não muda; cada capacidade nova entra em `callsFeatures`.
  it 'reads the hold feature only from an engine that takes calls, keeping c2y-calls-1' do
    expect(described_class.hold_calls?(engine)).to be(false)

    version({ calls: 'c2y-calls-1', callsFeatures: %w[recording hold] })
    described_class.refresh!(engine)
    expect(described_class.calls?(engine)).to be(true)
    expect(described_class.calls_features(engine)).to eq(%w[recording hold])
    expect(described_class.hold_calls?(engine)).to be(true)
  end

  it 'turns hold off without the feature, with another calls version, or with features that are not a list' do
    version({ calls: 'c2y-calls-1' })
    described_class.refresh!(engine)
    expect(described_class.calls?(engine)).to be(true)
    expect(described_class.hold_calls?(engine)).to be(false)

    version({ calls: 'c2y-calls-3', callsFeatures: %w[hold] })
    described_class.refresh!(engine)
    expect(described_class.calls?(engine)).to be(false)
    expect(described_class.hold_calls?(engine)).to be(false)

    version({ calls: 'c2y-calls-1', callsFeatures: 'hold' })
    described_class.refresh!(engine)
    expect(described_class.hold_calls?(engine)).to be(false)
  end

  # #3890: ouvir ao vivo também vem em `callsFeatures`, só de quem atende ligações.
  it 'lets a supervisor listen only with "listen" in callsFeatures' do
    expect(described_class.listen_calls?(engine)).to be(false)

    version({ calls: 'c2y-calls-1', callsFeatures: %w[recording hold] })
    described_class.refresh!(engine)
    expect(described_class.listen_calls?(engine)).to be(false)

    version({ calls: 'c2y-calls-1', callsFeatures: %w[recording hold listen] })
    described_class.refresh!(engine)
    expect(described_class.listen_calls?(engine)).to be(true)
  end

  # #3509: ligar para o cliente vem em `callsFeatures`; a versão continua c2y-calls-1 (trocar desligaria quem atende).
  it 'answers calls with c2y-calls-1 and places them only with "place" in callsFeatures' do
    expect(described_class.outgoing_calls?(nil)).to be(false)

    version({ calls: 'c2y-calls-1' })
    described_class.refresh!(engine)
    expect(described_class.calls?(engine)).to be(true)
    expect(described_class.outgoing_calls?(engine)).to be(false)

    version({ calls: 'c2y-calls-1', callsFeatures: %w[place] })
    described_class.refresh!(engine)
    expect([described_class.calls?(engine), described_class.outgoing_calls?(engine)]).to eq([true, true])

    version({ calls: 'c2y-calls-1', callsFeatures: 'place' })
    described_class.refresh!(engine)
    expect(described_class.outgoing_calls?(engine)).to be(false)

    version({ calls: 'c2y-calls-2', callsFeatures: %w[place] })
    described_class.refresh!(engine)
    expect([described_class.calls?(engine), described_class.outgoing_calls?(engine)]).to eq([false, false])
  end

  it 'keeps the previous value while the engine fails, until it expires' do
    version({ rich_native: %w[location], list_reply: true })
    described_class.refresh!(engine)

    stub_request(:get, url).to_return(status: 500, body: 'boom')
    described_class.refresh!(engine)
    stub_request(:get, url).to_timeout
    described_class.refresh!(engine)
    expect(described_class.types(engine)).to eq(%w[location])

    travel(described_class::CACHE_TTL + 1.second) { expect(described_class.types(engine)).to eq([]) }
  end

  it 'reports 401/403 to the tracker with the engine name and without the key, at most once an hour per engine' do
    tracker = instance_double(ChatwootExceptionTracker, capture_exception: nil)
    allow(ChatwootExceptionTracker).to receive(:new).and_return(tracker)
    stub_request(:get, url).to_return(status: 401, body: 'no')
    stub_request(:get, 'https://outro.example/api/server/version').to_return(status: 403, body: 'no')

    with_modified_env(WAHA_API_KEY: 'segredo-do-motor') do
      3.times { described_class.refresh!(engine) }
      described_class.refresh!('https://outro.example/')
    end

    expect(ChatwootExceptionTracker).to have_received(:new).twice do |error|
      expect(error.message).not_to include('segredo-do-motor')
    end
    expect(ChatwootExceptionTracker).to have_received(:new).with(having_attributes(message: a_string_including(engine, '401'))).once
    travel(described_class::UNAUTHORIZED_REPORT_TTL + 1.second) { described_class.refresh!(engine) }
    expect(tracker).to have_received(:capture_exception).exactly(3).times
  end

  describe Waha::EngineCapabilitiesRefreshJob do
    before { create(:account).enable_features!(Waha::RichNative::FLAG) }

    it 'refreshes every listed engine, one failing not stopping the other' do
      stub_request(:get, url).to_timeout
      stub_request(:get, 'https://outro.example/api/server/version')
        .to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: { autonomia: { rich_native: %w[contact] } }.to_json)

      described_class.perform_now

      expect(Waha::EngineCapabilities.types('https://outro.example/')).to eq(%w[contact])
      expect(Waha::EngineCapabilities.types(engine)).to eq([])
    end

    it 'does nothing without the engine list' do
      allow(HTTParty).to receive(:get)

      with_modified_env(WAHA_RICH_NATIVE_ENGINES: '') { described_class.perform_now }

      expect(HTTParty).not_to have_received(:get)
    end

    it 'does not call the engines when no account has the flag' do
      Account.find_each { |account| account.disable_features!(Waha::RichNative::FLAG) }
      allow(HTTParty).to receive(:get)

      described_class.perform_now

      expect(HTTParty).not_to have_received(:get)
    end

    it 'is a valid sidekiq-cron entry, every 5 minutes' do
      entry = YAML.load_file(Rails.root.join('config/schedule.yml'))['waha_engine_capabilities_refresh_job']
      job = Sidekiq::Cron::Job.new(name: 'waha_engine_capabilities_refresh_job', **entry.symbolize_keys)

      expect(job.valid?).to be(true)
      expect(entry).to include('cron' => '*/5 * * * *', 'class' => described_class.name, 'queue' => 'scheduled_jobs')
    end
  end
end
