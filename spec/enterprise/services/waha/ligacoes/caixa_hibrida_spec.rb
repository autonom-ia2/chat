require 'rails_helper'

# #3748: em coexistência a API oficial não tem Calling; na caixa oficial com o WhatsApp Híbrido, a ligação passa pela
# sessão WAHA auxiliar (`hybrid-<número>`), que vive no motor padrão.
describe Waha::Ligacoes::Caixa do
  let(:motor_padrao) { 'https://waha.example' }
  let(:canal) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:inbox) { canal.inbox }
  let!(:conexao) do
    WhatsappHybrid::Connection.create!(account: canal.account, inbox: inbox, session_name: 'hybrid-5511900000001', status: 'connected')
  end
  let(:waha) do
    create(:channel_api, account: canal.account, webhook_url: 'https://outro.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => '5511900000002', 'c2y_calls' => true })
  end

  around do |example|
    with_modified_env(WAHA_API_URL: motor_padrao, WAHA_API_KEY: 'chave', WAHA_RICH_NATIVE_ENGINES: "#{motor_padrao},https://outro.example") do
      example.run
    end
  end

  before { WhatsappHybrid::Config.forget_inbox(inbox.id) }

  describe '.da_sessao' do
    it 'acha a caixa WAHA pela sessão dela e a caixa oficial pela sessão do Híbrido' do
      caixa_waha = waha.inbox

      expect(described_class.da_sessao('5511900000002')).to eq(caixa_waha)
      expect(described_class.da_sessao('hybrid-5511900000001')).to eq(inbox)
      expect(described_class.da_sessao('5511900000009')).to be_nil
    end
  end

  describe 'a caixa oficial com o Híbrido' do
    it 'é caixa de ligação; a chave fica no provider_config, com a sessão e o motor do Híbrido' do
      expect(described_class.de_ligacao?(inbox)).to be(true)
      expect(described_class.ligada?(inbox)).to be(false)
      expect(described_class.sessao(inbox)).to eq('hybrid-5511900000001')
      expect(described_class.motor(inbox)).to eq("#{motor_padrao}/")

      allow(inbox).to receive(:update_account_cache).and_call_original

      described_class.gravar!(inbox) { |atributos| atributos.merge(described_class::CHAVE => true) }

      expect(inbox).to have_received(:update_account_cache)

      expect(canal.reload.provider_config).to include('c2y_calls' => true, 'api_key' => canal.provider_config['api_key'])
      expect(described_class.ligada?(inbox.reload)).to be(true)
    end

    it 'sem o Híbrido, a caixa oficial não é caixa de ligação, nem com a chave gravada' do
      conexao.destroy!
      WhatsappHybrid::Config.forget_inbox(inbox.id)
      canal.update!(provider_config: canal.provider_config.merge('c2y_calls' => true))

      expect(described_class.de_ligacao?(inbox.reload)).to be(false)
      expect(described_class.ligada?(inbox)).to be(false)
    end

    it 'o motor padrão fora da lista de motores: nenhum motor' do
      with_modified_env(WAHA_RICH_NATIVE_ENGINES: 'https://outro.example') do
        expect(described_class.motor(inbox)).to be_nil
      end
    end
  end

  it 'a caixa WAHA comum segue igual: sessão, motor e chave do canal' do
    expect(described_class.sessao(waha.inbox)).to eq('5511900000002')
    expect(described_class.motor(waha.inbox)).to eq('https://outro.example/')
    expect(described_class.ligada?(waha.inbox)).to be(true)
  end

  describe Waha::Ligacoes::Motor do
    it 'fala com o motor padrão, pela sessão do Híbrido' do
      allow(Waha::EngineCapabilities).to receive(:calls?).and_return(false)
      allow(Waha::EngineCapabilities).to receive(:calls?).with("#{motor_padrao}/").and_return(true)
      motor = described_class.new(inbox)

      expect(motor.sessao).to eq('hybrid-5511900000001')
      expect(motor.atende_ligacoes?).to be(true)
      expect(motor.client).to be_a(Waha::Client)
    end
  end

  describe Waha::Ligacoes::Chave do
    let(:client) { instance_double(Waha::Client) }
    let(:motor) { Waha::Ligacoes::Motor.new(inbox, client: client) }
    let(:chave) { described_class.new(inbox, motor: motor) }

    before do
      canal.account.enable_features!(described_class::FLAG)
      allow(Waha::EngineCapabilities).to receive(:calls?).with("#{motor_padrao}/").and_return(true)
    end

    it 'aparece e liga sem a flag do motor próprio: a sessão do Híbrido já vive no motor padrão' do
      expect(canal.account.feature_enabled?(Waha::RichNative::FLAG)).to be(false)
      allow(client).to receive(:get_session).and_return(
        { 'status' => 'WORKING', 'config' => { 'webhooks' => [{ 'url' => 'x' }] } },
        { 'status' => 'WORKING', 'config' => { 'c2yCalls' => { 'enabled' => true } } }
      )
      allow(client).to receive(:update_session)

      expect(chave.na_conta?).to be(true)
      expect(chave.motivo).to be_nil

      chave.mudar!(true)

      expect(client).to have_received(:update_session)
        .with('hybrid-5511900000001', config: { 'webhooks' => [{ 'url' => 'x' }], 'c2yCalls' => { 'enabled' => true } })
      expect(canal.reload.provider_config['c2y_calls']).to be(true)
      # O motor reinicia a sessão para aplicar: a parada de 2 s é nossa, não queda (#3748, 12/12).
      expect(Waha::ReinicioNosso.ativo?('hybrid-5511900000001')).to be(true)
    end

    it 'o motor padrão sem ligações: diz o motivo e não liga' do
      allow(Waha::EngineCapabilities).to receive(:calls?).with("#{motor_padrao}/").and_return(false)

      expect(chave.motivo).to eq('motor_sem_ligacoes')
      expect { chave.mudar!(true) }.to raise_error(described_class::Recusada)
      expect(canal.reload.provider_config).not_to have_key('c2y_calls')
    end
  end

  describe Waha::Ligacoes::Limite do
    it 'guarda o limite por dia ao lado da chave, no provider_config' do
      described_class.new(inbox).mudar!(5)

      expect(canal.reload.provider_config['c2y_calls_limite_por_dia']).to eq(5)
      expect(described_class.new(inbox.reload).por_dia).to eq(5)

      described_class.new(inbox).mudar!(nil)
      expect(canal.reload.provider_config).not_to have_key('c2y_calls_limite_por_dia')
    end
  end

  describe WhatsappHybrid::SessionManager do
    let(:client) { instance_double(Waha::Client, create_session: {}) }
    let(:assigner) { instance_double(WhatsappProxy::Assigner, for: nil, mark_pending!: nil) }

    before do
      allow(client).to receive(:get_session).and_return({}, {})
      allow(WhatsappProxy::Hold).to receive(:wait!)
    end

    it 'a sessão que nasce de novo já atende quando a chave da caixa está ligada' do
      canal.update!(provider_config: canal.provider_config.merge('c2y_calls' => true))

      described_class.new(conexao.reload, client: client, proxy_assigner: assigner).ensure_session!

      expect(client).to have_received(:create_session)
        .with('hybrid-5511900000001', start: true, config: hash_including(c2yCalls: { enabled: true }))
    end

    it 'com a chave desligada, a sessão nasce como antes' do
      described_class.new(conexao, client: client, proxy_assigner: assigner).ensure_session!

      expect(client).to have_received(:create_session).with('hybrid-5511900000001', start: true, config: hash_excluding(:c2yCalls))
    end
  end
end
