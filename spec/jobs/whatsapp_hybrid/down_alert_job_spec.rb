require 'rails_helper'

# #2112: a queda do WhatsApp API só vira aviso se durar a carência (o motor reconecta em segundos).
RSpec.describe WhatsappHybrid::DownAlertJob do
  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:inbox) { channel.inbox }
  let(:admin) { create(:user, account: inbox.account, role: :administrator) }
  let(:connection) do
    WhatsappHybrid::Connection.create!(account: inbox.account, inbox: inbox, session_name: 'hybrid-queda', status: 'connected',
                                       connected_phone: channel.phone_number.delete('^0-9'), risk_accepted_at: Time.current)
  end
  let(:client) { instance_double(Waha::Client) }
  let(:avisos) { Autonomia::Guide::Aviso.where(account: inbox.account, user: admin) }

  before do
    admin
    Redis::Alfred.delete(WhatsappHybrid::DownAlert.chave_da_queda(connection))
    allow(Waha::Client).to receive(:new).and_return(client)
    allow(client).to receive(:get_session).and_return({ 'status' => 'FAILED' })
    allow(client).to receive(:update_session)
  end

  def estado(status)
    WhatsappHybrid::WebhookEventJob.perform_now(connection.id, 'session.status', { 'status' => status })
  end

  def conferencias
    enqueued_jobs.select { |job| job['job_class'] == described_class.name }.map { |job| job['arguments'] }
  end

  def conferir_todas
    conferencias.each { |args| described_class.perform_now(*args) }
  end

  it 'queda que continua depois da carência avisa uma vez cada administrador, no instante da queda' do
    queda = Time.current.change(usec: 0)
    travel_to(queda) { estado('FAILED') }
    expect(conferencias.size).to eq(1)

    travel_to(queda + WhatsappHybrid::DownAlert::CARENCIA) { conferir_todas }
    travel_to(queda + WhatsappHybrid::DownAlert::CARENCIA) { conferir_todas }

    expect(avisos.count).to eq(1)
    expect(avisos.first.texto).to include(inbox.name)
    expect(connection.reload.down_alerted_at).to eq(queda)
  end

  it 'piscada (caiu e voltou antes da carência) não avisa' do
    estado('STARTING')
    estado('WORKING')

    conferir_todas

    expect(avisos.count).to eq(0)
    expect(connection.reload.down_alerted_at).to be_nil
  end

  it 'caiu, voltou e caiu de novo: só a queda mais recente conta, sem aviso adiantado' do
    inicio = Time.current.change(usec: 0)
    travel_to(inicio) { estado('FAILED') }
    travel_to(inicio + 1.minute) { estado('WORKING') }
    travel_to(inicio + 4.minutes) { estado('FAILED') }
    primeira, segunda = conferencias

    travel_to(inicio + 5.minutes) { described_class.perform_now(*primeira) }
    expect(avisos.count).to eq(0)

    travel_to(inicio + 9.minutes) { described_class.perform_now(*segunda) }
    expect(avisos.count).to eq(1)
    expect(connection.reload.down_alerted_at).to eq(inicio + 4.minutes)
  end

  it 'o webhook de volta se perdeu: a conferência pergunta ao motor e não avisa se a sessão já está funcionando' do
    estado('FAILED')
    allow(client).to receive(:get_session).and_return({ 'status' => 'WORKING', 'me' => { 'id' => "#{connection.connected_phone}@c.us" } })
    allow(client).to receive(:capping).and_return({})

    conferir_todas

    expect(avisos.count).to eq(0)
    expect(connection.reload.status).to eq('connected')
  end

  it 'motor sem resposta durante toda a carência conta como queda e avisa' do
    allow(client).to receive(:get_session).and_raise(Waha::Client::Timeout, 'sem resposta')
    WhatsappHybrid::SessionManager.new(connection).refresh!(sync_proxy: false)
    expect(connection.reload.status).to eq('disconnected')
    conferir_todas
    expect(avisos.count).to eq(1)
  end

  it 'chave velha esquecida no Redis não impede o aviso da queda nova' do
    Redis::Alfred.setex(WhatsappHybrid::DownAlert.chave_da_queda(connection), 1, 3600)

    estado('FAILED')
    conferir_todas

    expect(avisos.count).to eq(1)
  end

  it 'sem Redis para agendar, avisa na hora (queda de verdade nunca fica sem aviso)' do
    allow(Redis::Alfred).to receive(:setex).and_raise(Redis::CannotConnectError)

    estado('FAILED')

    expect(conferencias).to be_empty
    expect(avisos.count).to eq(1)
  end

  it 'a caixa voltou entre a conferência e o aviso: não marca nem avisa' do
    estado('FAILED')
    marco = conferencias.first.last
    connection.reload.update!(status: 'connected')

    WhatsappHybrid::DownAlert.new(connection).avisar!(marco)

    expect(avisos.count).to eq(0)
    expect(connection.reload.down_alerted_at).to be_nil
  end

  # #4130: a caixa híbrida atende pelo oficial. O aviso diz só o que parou, e só chama quando alguém deixa de ser atendido.
  describe 'o que parou' do
    def caiu!
      estado('FAILED')
      conferir_todas
    end

    def atende_ligacoes!
      channel.update_columns(provider_config: channel.provider_config.merge('c2y_calls' => true)) # rubocop:disable Rails/SkipsModelValidations
      connection.reload
    end

    it 'só as respostas depois de 24 horas: avisa sem sino nem e-mail', :aggregate_failures do
      caiu!

      expect(avisos.sole).to have_attributes(gravidade: 'agir', texto: a_string_including('after 24 hours', 'Everything else works'))
      expect(Notification.where(notification_type: :guide_alert)).to be_empty
    end

    it 'só as ligações, com o envio desligado: urgente, e fala das ligações', :aggregate_failures do
      connection.update!(routing_enabled: false)
      atende_ligacoes!

      caiu!

      expect(avisos.sole).to have_attributes(gravidade: 'urgente', texto: a_string_including('stopped ringing', 'Messages work'))
      expect(avisos.sole.texto).not_to include('24 hours')
    end

    it 'respostas e ligações: urgente, e fala das duas', :aggregate_failures do
      atende_ligacoes!

      caiu!

      expect(avisos.sole).to have_attributes(gravidade: 'urgente', texto: a_string_including('stopped ringing', '24 hours'))
    end

    it 'com o oficial também sem acesso: urgente, e não diz que o resto funciona', :aggregate_failures do
      channel.prompt_reauthorization!

      caiu!

      expect(avisos.sole).to have_attributes(gravidade: 'urgente', texto: a_string_including('may be down'))
      expect(avisos.sole.texto).not_to include('works')
    end

    describe 'com o celular lendo as mensagens não suportadas' do
      around do |exemplo|
        with_modified_env('WAHA_API_URL' => 'https://waha.test', 'WAHA_API_KEY' => 'chave-waha-teste', 'WHATSAPP_HYBRID_ACCOUNT_IDS' => '*') do
          exemplo.run
        end
      end

      before { inbox.account.enable_features!(WhatsappHybrid::UnsupportedRecovery::FEATURE) }

      def sem_origens!
        connection.update!(disabled_origins: WhatsappHybrid::Connection::ORIGINS)
      end

      it 'só a leitura: avisa sem sino nem e-mail, e não promete as que já chegaram', :aggregate_failures do
        sem_origens!

        caiu!

        expect(avisos.sole).to have_attributes(gravidade: 'agir', texto: a_string_including('without their text', 'the next ones', 'QR code'))
        expect(avisos.sole.texto).not_to include('24 hours')
        expect(avisos.sole.texto).not_to include('ringing')
        expect(Notification.where(notification_type: :guide_alert)).to be_empty
      end

      it 'a leitura e as respostas: sem sino, e fala das duas', :aggregate_failures do
        caiu!

        expect(avisos.sole).to have_attributes(gravidade: 'agir', texto: a_string_including('24 hours', 'without their text'))
      end

      it 'a leitura e as ligações: urgente, e fala das duas', :aggregate_failures do
        sem_origens!
        atende_ligacoes!

        caiu!

        expect(avisos.sole).to have_attributes(gravidade: 'urgente', texto: a_string_including('stopped ringing', 'without their text'))
        expect(avisos.sole.texto).not_to include('24 hours')
      end

      it 'a leitura, as respostas e as ligações: urgente, e fala das três', :aggregate_failures do
        atende_ligacoes!

        caiu!

        expect(avisos.sole).to have_attributes(gravidade: 'urgente',
                                               texto: a_string_including('stopped ringing', '24 hours', 'without their text'))
      end

      it 'só a leitura, com o oficial também sem acesso: urgente, a caixa parou', :aggregate_failures do
        sem_origens!
        channel.prompt_reauthorization!

        caiu!

        expect(avisos.sole).to have_attributes(gravidade: 'urgente', texto: a_string_including('may be down'))
      end

      it 'sem a flag, ou com o envio desligado, o celular não lê nada: não avisa', :aggregate_failures do
        sem_origens!
        inbox.account.disable_features!(WhatsappHybrid::UnsupportedRecovery::FEATURE)
        caiu!
        inbox.account.enable_features!(WhatsappHybrid::UnsupportedRecovery::FEATURE)
        connection.reload.update!(status: 'connected', routing_enabled: false)
        caiu!

        expect(avisos).to be_empty
      end
    end

    it 'a caixa que não usa o celular para nada não avisa', :aggregate_failures do
      connection.update!(routing_enabled: false)
      caiu!
      connection.reload.update!(routing_enabled: true, status: 'connected')
      with_modified_env(WHATSAPP_HYBRID_ROUTING_ENABLED: 'false') { caiu! }
      connection.reload.update!(status: 'connected', disabled_origins: WhatsappHybrid::Connection::ORIGINS)
      caiu!

      expect(avisos).to be_empty
    end
  end

  it 'caixa pausada durante a carência não avisa' do
    estado('FAILED')
    connection.update!(paused_at: Time.current)

    conferir_todas

    expect(avisos.count).to eq(0)
  end
end
