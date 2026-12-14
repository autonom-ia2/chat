require 'rails_helper'

# #3748 (D3): um número atende ligações por uma caixa só da conta. A caixa WAHA comum e a caixa oficial com o Híbrido
# podem estar no mesmo celular.
describe Waha::Ligacoes::DonoDoNumero do
  let(:motor_padrao) { 'https://waha.example' }
  let(:canal) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false,
                              phone_number: '+5511987650001')
  end
  let(:inbox) { canal.inbox }
  let(:account) { canal.account }
  let(:waha) do
    create(:channel_api, account: account, webhook_url: 'https://outro.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => '5511987650001', 'c2y_calls' => true })
  end
  let(:client) { instance_double(Waha::Client, update_session: {}) }
  let(:chave) { Waha::Ligacoes::Chave.new(inbox, motor: Waha::Ligacoes::Motor.new(inbox, client: client)) }

  around do |example|
    with_modified_env(WAHA_API_URL: motor_padrao, WAHA_API_KEY: 'chave', WAHA_RICH_NATIVE_ENGINES: "#{motor_padrao},https://outro.example") do
      example.run
    end
  end

  before do
    WhatsappHybrid::Connection.create!(account: account, inbox: inbox, session_name: 'hybrid-5511987650001', status: 'connected')
    WhatsappHybrid::Config.forget_inbox(inbox.id)
    account.enable_features!(Waha::Ligacoes::Chave::FLAG)
    allow(Waha::EngineCapabilities).to receive(:calls?).and_return(true)
    allow(client).to receive(:get_session).and_return(
      { 'status' => 'WORKING', 'me' => { 'id' => '5511987650001:12@c.us' }, 'config' => { 'c2yCalls' => { 'enabled' => true } } }
    )
  end

  it 'o número que a outra caixa já atende é recusado, com ela na mão' do
    caixa_waha = waha.inbox

    expect { chave.mudar!(true) }.to raise_error(Waha::Ligacoes::Chave::NumeroJaAtendido) { |e| expect(e.caixa).to eq(caixa_waha) }
    expect(canal.reload.provider_config).not_to have_key('c2y_calls')
    expect(client).not_to have_received(:update_session)
  end

  it 'com a troca, a outra larga as ligações (mesmo com o motor dela fora) e esta liga, gravando o número' do
    caixa_waha = waha.inbox

    chave.mudar!(true, trocar: ->(outra) { outra == caixa_waha })

    expect(waha.reload.additional_attributes['c2y_calls']).to be(false)
    expect(canal.reload.provider_config).to include('c2y_calls' => true, 'c2y_calls_numero' => '551187650001')
    expect(described_class.outra(caixa_waha, '551187650001')).to eq(inbox)
  end

  it 'na troca, se o motor desta recusar, a outra segue atendendo' do
    waha
    allow(client).to receive(:update_session).and_raise(Waha::Client::Timeout, 'x')

    expect { chave.mudar!(true, trocar: ->(_outra) { true }) }.to raise_error(Waha::Ligacoes::Chave::Recusada)
    expect(waha.reload.additional_attributes['c2y_calls']).to be(true)
  end

  it 'outra caixa do mesmo número ligando agora: recusa, para não haver duas donas' do
    Redis::LockManager.new.lock(format(Waha::Ligacoes::Chave::TRAVA_DO_NUMERO, conta: account.id, numero: '551187650001'), 60)

    expect { chave.mudar!(true) }.to raise_error(Waha::Ligacoes::Chave::Recusada, 'number busy')
    expect(canal.reload.provider_config).not_to have_key('c2y_calls')
  ensure
    Redis::LockManager.new.unlock(format(Waha::Ligacoes::Chave::TRAVA_DO_NUMERO, conta: account.id, numero: '551187650001'))
  end

  it 'sem permissão de trocar, segue recusado' do
    waha

    expect { chave.mudar!(true, trocar: ->(_outra) { false }) }.to raise_error(Waha::Ligacoes::Chave::NumeroJaAtendido)
    expect(waha.reload.additional_attributes['c2y_calls']).to be(true)
  end

  # O número gravado e o comparado ficam sem o nono dígito (WhatsappHybrid::SameNumberInboxes.canonical).
  it 'o celular antigo, sem o nono dígito, é o mesmo número; chave desligada ou sem número não contam' do
    waha.update!(additional_attributes: waha.additional_attributes.merge('session' => '551187650001'))
    expect(described_class.outra(inbox, '551187650001')).to eq(waha.inbox)

    waha.update!(additional_attributes: waha.additional_attributes.merge('c2y_calls' => false))
    expect(described_class.outra(inbox, '551187650001')).to be_nil
    expect(described_class.outra(inbox, nil)).to be_nil
  end

  it 'a caixa antiga com a sessão sem número no nome responde pelo aparelho conectado nela' do
    waha.update!(additional_attributes: waha.additional_attributes.merge('session' => 'loja-centro'))
    cliente_da_outra = instance_double(Waha::Client)
    allow(cliente_da_outra).to receive(:get_session).with('loja-centro', timeout: described_class::LEITURA)
                                                    .and_return({ 'me' => { 'id' => '5511987650001@c.us' } })
    allow(Waha::Ligacoes::Motor).to receive(:new).and_call_original
    allow(Waha::Ligacoes::Motor).to receive(:new).with(waha.inbox)
                                                 .and_return(Waha::Ligacoes::Motor.new(waha.inbox, client: cliente_da_outra))

    expect(described_class.outra(inbox, '551187650001')).to eq(waha.inbox)

    allow(cliente_da_outra).to receive(:get_session).and_raise(Waha::Client::Timeout, 'x')
    expect(described_class.outra(inbox, '551187650001')).to be_nil
  end

  it 'desligar apaga o número gravado' do
    chave.mudar!(true, trocar: ->(_outra) { true })
    allow(client).to receive(:get_session).and_return(
      { 'status' => 'WORKING', 'me' => { 'id' => '5511987650001@c.us' }, 'config' => { 'c2yCalls' => { 'enabled' => false } } }
    )

    chave.mudar!(false)

    expect(canal.reload.provider_config).to include('c2y_calls' => false)
    expect(canal.provider_config).not_to have_key('c2y_calls_numero')
  end

  describe 'o motivo da caixa oficial com o Híbrido' do
    it 'diz o único passo que falta: conectar de novo ou retomar' do
      conexao = WhatsappHybrid::Connection.find_by(inbox_id: inbox.id)
      expect(chave.motivo).to be_nil

      conexao.update!(status: 'disconnected')
      expect(Waha::Ligacoes::Chave.new(inbox).motivo).to eq('hibrido_desconectado')

      conexao.update!(status: 'connected', paused_at: Time.current)
      expect(Waha::Ligacoes::Chave.new(inbox).motivo).to eq('hibrido_pausado')
      expect { Waha::Ligacoes::Chave.new(inbox).mudar!(true) }.to raise_error(Waha::Ligacoes::Chave::Recusada)
    end
  end
end
