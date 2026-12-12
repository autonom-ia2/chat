require 'rails_helper'

RSpec.describe AccountEmailOauthApp do
  let(:account) { create(:account) }

  def build_app(tenant_id: nil)
    described_class.new(
      account: account, provider: 'microsoft',
      client_id: SecureRandom.uuid, client_secret: SecureRandom.hex(20),
      tenant_id: tenant_id
    )
  end

  describe 'tenant_id' do
    it 'persists into the settings jsonb via store_accessor' do
      app = build_app(tenant_id: 'a1b2c3d4-1111-2222-3333-444455556666')
      app.save!

      expect(app.reload.settings['tenant_id']).to eq('a1b2c3d4-1111-2222-3333-444455556666')
    end

    it 'accepts GUID, verified domain and identity platform literals' do
      %w[a1b2c3d4-1111-2222-3333-444455556666 contoso.com.br common organizations consumers].each do |tenant|
        expect(build_app(tenant_id: tenant)).to be_valid
      end
    end

    it 'is optional (multi-tenant apps keep using /common)' do
      expect(build_app(tenant_id: nil)).to be_valid
      expect(build_app(tenant_id: '')).to be_valid
    end

    it 'rejects values that could break the endpoint URL' do
      ['evil/../../path', 'a b c', 'tenant?x=1', 'x'].each do |tenant|
        expect(build_app(tenant_id: tenant)).not_to be_valid
      end
    end
  end

  # D11 (#3793): o dia em que o segredo vence, para o lembrete.
  describe 'segredo_vence_em' do
    it 'guarda a data no settings e a devolve como data' do
      app = build_app
      app.segredo_vence_em = '2028-12-12'
      app.save!

      expect(app.reload.settings['segredo_vence_em']).to eq('2028-12-12')
      expect(app.segredo_vence_em_data).to eq(Date.new(2028, 12, 12))
    end

    it 'guarda no formato AAAA-MM-DD mesmo quando chega em outro formato ISO' do
      app = build_app
      app.segredo_vence_em = '20281212'

      expect(app.segredo_vence_em).to eq('2028-12-12')
    end

    it 'marca a data estimada como booleano' do
      app = build_app
      app.segredo_vence_estimado = 'true'
      expect(app.segredo_vence_estimado?).to be(true)
      app.segredo_vence_estimado = nil
      expect(app.segredo_vence_estimado?).to be(false)
    end

    it 'é opcional e recusa o que não é data' do
      expect(build_app.tap { |app| app.segredo_vence_em = '' }).to be_valid
      expect(build_app.tap { |app| app.segredo_vence_em = '2028-02-30' }).not_to be_valid
      expect(build_app.tap { |app| app.segredo_vence_em = 'amanhã' }).not_to be_valid
    end
  end
end
