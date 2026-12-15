require 'rails_helper'

RSpec.describe Redis::SecureStorage do
  let(:key) { "secure-storage-spec:#{SecureRandom.hex(8)}" }
  let(:encryption_env) do
    {
      'ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY' => 'primary-key',
      'ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY' => 'deterministic-key',
      'ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT' => 'key-derivation-salt'
    }
  end

  around do |example|
    with_modified_env(encryption_env) { example.run }
  end

  after do
    Redis::Alfred.delete(key)
  end

  it 'stores encrypted data and decrypts it when read' do
    described_class.set(key, { access_token: 'secret-access-token' }, 10.minutes)

    raw_value = Redis::Alfred.get(key)
    expect(raw_value).not_to include('secret-access-token')
    expect(JSON.parse(described_class.get(key))).to eq('access_token' => 'secret-access-token')
  end

  # #3617: o upgrade 4.20.3 grava em JSON; o que estava no Redis antes (Marshal) continua legível, sem Marshal.load.
  it 'reads data written before the switch to JSON' do
    secret = ActiveSupport::KeyGenerator.new(Rails.application.secret_key_base).generate_key('redis_secure_storage', 32)
    legacy = ActiveSupport::MessageEncryptor.new(secret, cipher: 'aes-256-gcm', serializer: Marshal)
    Redis::Alfred.set(key, legacy.encrypt_and_sign({ access_token: 'old-token' }.to_json))
    allow(Marshal).to receive(:load).and_call_original

    expect(JSON.parse(described_class.get(key))).to eq('access_token' => 'old-token')
    expect(Marshal).not_to have_received(:load)
  end

  it 'returns nil for corrupted encrypted data' do
    Redis::Alfred.set(key, 'not-encrypted-data')

    expect(described_class.get(key)).to be_nil
  end

  it 'refuses to write sensitive data without encryption configuration' do
    with_modified_env(encryption_env.transform_values { nil }) do
      expect do
        described_class.set(key, { access_token: 'secret-access-token' }, 10.minutes)
      end.to raise_error(described_class::EncryptionNotConfigured)
    end
  end

  it 'refuses to read sensitive data without encryption configuration' do
    with_modified_env(encryption_env.transform_values { nil }) do
      expect { described_class.get(key) }.to raise_error(described_class::EncryptionNotConfigured)
    end
  end
end
