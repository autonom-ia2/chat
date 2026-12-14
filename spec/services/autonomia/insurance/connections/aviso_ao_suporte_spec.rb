require 'rails_helper'

# #3736: a queda por causa NOSSA avisa a equipe por e-mail, uma vez por queda, e a volta avisa de novo. Os casos
# passam pelo `Sync`, que é por onde a conexão muda de estado na vida real (Conectar, Conferir e o healthcheck).
RSpec.describe Autonomia::Insurance::Connections::AvisoAoSuporte do
  let(:account) { create(:account, name: 'Corretora Exemplo') }
  let(:mailer) { AdministratorNotifications::CotacaoConexaoMailer }
  let(:record) { Autonomia::Insurance::Connection.create!(account: account, username: 'c@x.com', password: 'segredo') }

  before { enable_test_encryption! }

  around do |example|
    with_modified_env('WHATSAPP_CONNECTION_HELP_EMAIL' => 'suporte@exemplo.com', 'SMTP_ADDRESS' => 'smtp.example.com') { example.run }
  end

  def connector_answering(status_payload)
    instance_double(Autonomia::Insurance::Connector::Mock,
                    open_session: { 'platform' => 'agger', 'data' => { 'token' => 'x' },
                                    'expires_at' => 3.hours.from_now.utc.iso8601 },
                    connection_status: status_payload)
  end

  def falha(cause, actor)
    connector_answering({ 'status' => 'degraded', 'reason' => 'falhou', 'failure' => { 'cause' => cause, 'actor' => actor } })
  end

  # Como o healthcheck chama: sem varredura.
  def sincronizar(connector)
    Autonomia::Insurance::Connections::Sync.new(record.reload, connector: connector, scan_capabilities: false).call
  end

  let(:integracao_velha) { falha('integration_outdated', 'autonomia') }
  let(:pronta) { connector_answering({ 'status' => 'ready', 'account_label' => 'CORRETORA X' }) }

  it 'avisa a equipe uma vez na queda por causa nossa, e não de novo a cada healthcheck' do
    # Act
    expect { sincronizar(integracao_velha) }.to have_enqueued_mail(mailer, :caiu).once
    expect { 2.times { sincronizar(integracao_velha) } }.not_to have_enqueued_mail(mailer)

    # Assert
    record.reload
    expect(record.suporte_avisado).to include('fora_desde' => record.fora_desde, 'causa' => 'integration_outdated')
    expect(record.public_payload[:equipe_avisada]).to be(true)
  end

  it 'na volta a pronta manda o e-mail de que voltou e tira a marca' do
    # Arrange
    sincronizar(integracao_velha)

    # Act
    expect { sincronizar(pronta) }.to have_enqueued_mail(mailer, :voltou).once

    # Assert
    record.reload
    expect(record.suporte_avisado).to be_nil
    expect(record.public_payload[:equipe_avisada]).to be(false)
  end

  it 'uma queda nova depois da volta é avisada de novo' do
    # Arrange
    travel_to(Time.zone.parse('2026-12-11 08:00')) { sincronizar(integracao_velha) }
    travel_to(Time.zone.parse('2026-12-11 09:00')) { sincronizar(pronta) }

    # Act / Assert
    travel_to(Time.zone.parse('2026-12-11 10:00')) do
      expect { sincronizar(falha('misconfigured', 'autonomia')) }.to have_enqueued_mail(mailer, :caiu).once
    end
    expect(record.reload.suporte_avisado['causa']).to eq('misconfigured')
  end

  it 'falha que a corretora resolve, ou que passa sozinha, não avisa ninguém' do
    expect do
      sincronizar(falha('credential_rejected', 'broker'))
      sincronizar(falha('sessions_full', 'broker'))
      sincronizar(falha('portal_unavailable', 'nobody'))
      sincronizar(connector_answering({ 'status' => 'human_required', 'reason' => 'captcha' }))
    end.not_to have_enqueued_mail(mailer)

    expect(record.reload.public_payload[:equipe_avisada]).to be(false)
  end

  it 'a falha do adapter que chega como erro também avisa' do
    # Arrange
    connector = instance_double(Autonomia::Insurance::Connector::Mock,
                                open_session: { 'platform' => 'agger', 'data' => { 'token' => 'x' },
                                                'expires_at' => 3.hours.from_now.utc.iso8601 })
    allow(connector).to receive(:connection_status).and_raise(
      Autonomia::Insurance::Connector::Error.new(:protocol, 'formato estranho',
                                                 { 'failure' => { 'cause' => 'integration_outdated', 'actor' => 'autonomia' } })
    )

    # Act / Assert
    expect { sincronizar(connector) }.to have_enqueued_mail(mailer, :caiu).once
    expect(record.reload.status).to eq('degraded')
  end

  it 'na mesma queda, a causa que passa a ser da corretora tira o "equipe avisada" sem mandar outro e-mail' do
    # Arrange
    sincronizar(integracao_velha)

    # Act
    expect { sincronizar(falha('credential_rejected', 'broker')) }.not_to have_enqueued_mail(mailer)

    # Assert
    expect(record.reload.public_payload[:equipe_avisada]).to be(false)
  end

  it 'sem endereço da equipe configurado, não manda, não marca e deixa o rastro no log' do
    allow(Rails.logger).to receive(:warn)

    with_modified_env('WHATSAPP_CONNECTION_HELP_EMAIL' => '') do
      expect { sincronizar(integracao_velha) }.not_to have_enqueued_mail(mailer)
    end

    expect(Rails.logger).to have_received(:warn).with(include('aviso_ao_suporte_sem_destino'))
    expect(record.reload.suporte_avisado).to be_nil
    expect(record.public_payload[:equipe_avisada]).to be(false)
  end

  it 'a fila que recusa o e-mail não derruba a sincronização nem deixa a marca de avisada, nem no objeto devolvido' do
    allow(mailer).to receive(:with).and_raise(StandardError, 'boom')

    devolvida = sincronizar(integracao_velha)

    expect(devolvida.status).to eq('degraded')
    expect(devolvida.public_payload[:equipe_avisada]).to be(false)
    expect(record.reload.suporte_avisado).to be_nil
  end

  it 'instalação que não manda e-mail de aviso não marca a queda como avisada' do
    with_modified_env('SMTP_ADDRESS' => nil) do
      expect { sincronizar(integracao_velha) }.not_to have_enqueued_mail(mailer)
    end

    expect(record.reload.suporte_avisado).to be_nil
  end

  it 'a volta lida antes de uma queda nova não apaga a marca dela nem manda "voltou"' do
    # Arrange: esta execução leu a conexão pronta, ainda com a marca da queda anterior...
    sincronizar(integracao_velha)
    marca = record.reload.metadata
    record.update_columns(status: 'ready') # rubocop:disable Rails/SkipsModelValidations
    antiga = Autonomia::Insurance::Connection.find(record.id)
    # ...e, antes do lock dela, outra sincronização gravou uma queda nova, já avisada.
    record.update_columns(status: 'degraded', metadata: marca) # rubocop:disable Rails/SkipsModelValidations

    # Act / Assert
    expect { described_class.new(antiga).call }.not_to have_enqueued_mail(mailer)
    expect(record.reload.suporte_avisado).to be_present
  end
end
