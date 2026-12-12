require 'rails_helper'

# #3748: ligar a chave das ligações grava a configuração da sessão, e o motor a reinicia para aplicar (STOPPED, STARTING,
# WORKING em 2 s). Nesse reinício a tela mostra "conectando" e não "desconectado", a saúde do proxy não conta queda, e o
# aviso de queda continua agendado com a carência: só sai se a sessão não voltar.
describe WhatsappHybrid::SessionManager do
  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:connection) do
    WhatsappHybrid::Connection.create!(account: channel.account, inbox: channel.inbox, session_name: 'hybrid-reinicio',
                                       status: 'connected', connected_phone: channel.phone_number.delete('^0-9'),
                                       risk_accepted_at: Time.current)
  end
  let(:manager) { described_class.new(connection, client: instance_double(Waha::Client)) }
  let(:alerta) { instance_double(WhatsappHybrid::DownAlert, agendar!: nil, voltou!: nil) }

  before do
    Redis::Alfred.delete(format(Waha::ReinicioNosso::CHAVE, sessao: 'hybrid-reinicio'))
    allow(WhatsappHybrid::DownAlert).to receive(:new).and_return(alerta)
    allow(WhatsappProxy::Health).to receive(:record_drop!)
  end

  it 'shows connecting, not disconnected, through the restart our config write caused, and keeps the drop check scheduled' do
    Waha::ReinicioNosso.marcar!('hybrid-reinicio')

    manager.apply_status!('disconnected')

    expect(connection.reload.status).to eq('connecting')
    expect(connection).not_to be_routable
    expect(WhatsappProxy::Health).not_to have_received(:record_drop!)
    expect(alerta).to have_received(:agendar!).once

    manager.apply_status!('connecting')
    manager.apply_status!('connected')

    expect(connection.reload.status).to eq('connected')
    expect(alerta).to have_received(:voltou!)
  end

  it 'still records a real drop when nobody wrote the config' do
    manager.apply_status!('connecting')

    expect(connection.reload.status).to eq('connecting')
    expect(WhatsappProxy::Health).to have_received(:record_drop!).with('hybrid-reinicio')
    expect(alerta).to have_received(:agendar!).once
  end

  it 'still shows disconnected when the engine stops without our config write' do
    manager.apply_status!('disconnected')

    expect(connection.reload.status).to eq('disconnected')
    expect(alerta).to have_received(:agendar!).once
  end

  it 'reads the engine state as it is when Redis is down' do
    allow(Redis::Alfred).to receive(:exists?).and_raise(Redis::CannotConnectError)

    manager.apply_status!('disconnected')

    expect(connection.reload.status).to eq('disconnected')
    expect(alerta).to have_received(:agendar!).once
  end

  it 'still counts a failure during our restart' do
    Waha::ReinicioNosso.marcar!('hybrid-reinicio')

    manager.apply_status!('failed')

    expect(connection.reload.status).to eq('failed')
    expect(WhatsappProxy::Health).to have_received(:record_drop!).with('hybrid-reinicio')
  end
end
