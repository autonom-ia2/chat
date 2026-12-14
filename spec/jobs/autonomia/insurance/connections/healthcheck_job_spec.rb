require 'rails_helper'

# O ping periódico existe porque "Última verificação" só mudava quando alguém clicava num botão — o
# corretor via "Autenticada" durante horas enquanto a conexão já estava morta.
RSpec.describe Autonomia::Insurance::Connections::HealthcheckJob, type: :job do
  let(:account) { create(:account, internal_attributes: { 'autonomia_insurance_enabled' => true }) }

  before { enable_test_encryption! }

  around do |example|
    with_modified_env INSURANCE_QUOTING_ENABLED: 'true' do
      example.run
    end
  end

  def connection(status:, account_record: account)
    record = Autonomia::Insurance::Connection.create!(account: account_record, username: 'c@x.com',
                                                      password: 'segredo')
    record.update!(status: status, last_healthcheck_at: 3.hours.ago)
    record
  end

  it 'pings a ready connection and refreshes the check timestamp' do
    # Arrange
    record = connection(status: 'ready')

    # Act
    described_class.new.perform

    # Assert
    expect(record.reload.last_healthcheck_at).to be_within(30.seconds).of(Time.current)
    expect(record.status).to eq('ready')
  end

  it 'never rediscovers products of a connection already read: that is the heavy scan and stays manual' do
    # Arrange
    lida_em = 2.days.ago.change(usec: 0)
    record = connection(status: 'ready')
    record.update!(last_capability_scan_at: lida_em)

    # Act
    described_class.new.perform

    # Assert — o ping é barato de propósito
    expect(record.reload.capabilities).to eq({})
    expect(record.last_capability_scan_at).to eq(lida_em)
  end

  # #3703, S1: quem conectou com o Aggilizador fora não ganhou o ScanJob do Conectar. Sem esta leitura, a
  # conexão voltava `ready` sem produto e a tela dizia "nenhum produto liberado" pelo motivo errado.
  it 'lê os produtos da conexão que nunca foi lida, quando ela volta a responder' do
    # Arrange
    record = connection(status: 'offline')

    # Act
    described_class.new.perform

    # Assert
    expect(record.reload.status).to eq('ready')
    expect(record.last_capability_scan_at).to be_present
    expect(record.capabilities['products']).to be_present
  end

  it 'leaves auth_required alone when the broker has to act, so a refused password is not retried' do
    # Arrange — insistir com credencial recusada é o caminho para bloquear a conta da corretora
    record = connection(status: 'auth_required')
    record.update!(metadata: { 'last_failure' => { 'cause' => 'credential_rejected', 'actor' => 'broker' } })
    checked_at = record.last_healthcheck_at

    # Act
    described_class.new.perform

    # Assert
    expect(record.reload.last_healthcheck_at).to be_within(1.second).of(checked_at)
  end

  # Auditoria da conexão, 05/11/2026: a conta 16 ficou parada de 25/10 a 01/11 em `auth_required` com a
  # senha certa, porque o estado nunca era revisitado — fosse de quem fosse a falha.
  describe 'auth_required que não depende da corretora' do
    it 'volta a ser tentado depois de uma hora' do
      # Arrange — falha sem dono (sessão recusada depois de renovar), verificada há 3 horas
      record = connection(status: 'auth_required')
      record.update!(metadata: { 'last_failure' => { 'cause' => 'session_lost', 'actor' => 'nobody' } })

      # Act
      described_class.new.perform

      # Assert — o Mock aceita a senha, então a conexão sai de auth_required sozinha
      expect(record.reload.status).to eq('ready')
      expect(record.last_healthcheck_at).to be_within(30.seconds).of(Time.current)
    end

    it 'deixa parada a linha sem classificação, porque pode ser senha recusada' do
      # Arrange — linha gravada antes de existir last_failure
      record = connection(status: 'auth_required')
      checked_at = record.last_healthcheck_at

      # Act
      described_class.new.perform

      # Assert
      expect(record.reload.status).to eq('auth_required')
      expect(record.last_healthcheck_at).to be_within(1.second).of(checked_at)
    end

    it 'não tenta de novo antes de uma hora' do
      # Arrange
      record = connection(status: 'auth_required')
      record.update!(last_healthcheck_at: 20.minutes.ago,
                     metadata: { 'last_failure' => { 'cause' => 'session_lost', 'actor' => 'nobody' } })
      checked_at = record.last_healthcheck_at

      # Act
      described_class.new.perform

      # Assert
      expect(record.reload.status).to eq('auth_required')
      expect(record.last_healthcheck_at).to be_within(1.second).of(checked_at)
    end
  end

  # "Sessões lotadas" (auditoria da conexão, achado 4): cada tentativa é um login recusado a mais, e
  # quem libera a vaga é a corretora. Uma por hora, não uma a cada 30 minutos.
  describe 'offline por sessões lotadas' do
    let(:lotadas) { { 'last_failure' => { 'cause' => 'sessions_full', 'actor' => 'broker' } } }

    it 'não tenta de novo antes de uma hora' do
      # Arrange
      record = connection(status: 'offline')
      record.update!(last_healthcheck_at: 30.minutes.ago, metadata: lotadas)
      checked_at = record.last_healthcheck_at

      # Act
      described_class.new.perform

      # Assert
      expect(record.reload.status).to eq('offline')
      expect(record.last_healthcheck_at).to be_within(1.second).of(checked_at)
    end

    it 'tenta de novo depois de uma hora, e volta sozinha quando a vaga abriu' do
      # Arrange
      record = connection(status: 'offline')
      record.update!(last_healthcheck_at: 61.minutes.ago, metadata: lotadas)

      # Act
      described_class.new.perform

      # Assert — o Mock aceita o login, como o portal depois de a corretora liberar a vaga
      expect(record.reload.status).to eq('ready')
      expect(record.last_healthcheck_at).to be_within(30.seconds).of(Time.current)
    end

    it 'não recua para offline de outra causa: portal fora continua de 30 em 30 minutos' do
      # Arrange
      record = connection(status: 'offline')
      record.update!(last_healthcheck_at: 30.minutes.ago,
                     metadata: { 'last_failure' => { 'cause' => 'portal_unavailable', 'actor' => 'nobody' } })

      # Act
      described_class.new.perform

      # Assert
      expect(record.reload.last_healthcheck_at).to be_within(30.seconds).of(Time.current)
    end
  end

  it 'skips accounts with the module turned off' do
    # Arrange
    other = create(:account)
    record = connection(status: 'ready', account_record: other)
    checked_at = record.last_healthcheck_at

    # Act
    described_class.new.perform

    # Assert
    expect(record.reload.last_healthcheck_at).to be_within(1.second).of(checked_at)
  end

  it 'keeps checking the other connections when one blows up' do
    # Arrange
    broken = connection(status: 'ready')
    other_account = create(:account, internal_attributes: { 'autonomia_insurance_enabled' => true })
    healthy = connection(status: 'ready', account_record: other_account)
    allow(Autonomia::Insurance::Connections::Sync).to receive(:new).and_call_original
    allow(Autonomia::Insurance::Connections::Sync).to receive(:new)
      .with(having_attributes(id: broken.id), any_args).and_raise('boom')

    # Act / Assert
    expect { described_class.new.perform }.not_to raise_error
    expect(healthy.reload.last_healthcheck_at).to be_within(30.seconds).of(Time.current)
  end

  # REDE DE SEGURANCA. Em 06/09/2026 a conta 16 ficou presa em `discovering`: o proxy cortou a
  # requisicao da descoberta, o processo morreu no meio, e a tela desabilita os botoes justamente
  # nesse estado — o corretor ficou sem conseguir nem tentar de novo, e o ping de 30 em 30 minutos
  # nao cobria o estado.
  describe 'conexao presa em estado de passagem' do
    it 'recupera a que esta parada ha tempo demais' do
      # Arrange
      record = travel_to(30.minutes.ago) { connection(status: 'discovering') }

      # Act
      described_class.perform_now

      # Assert — nada aqui adivinha o que houve: ela e re-sincronizada e o resultado decide
      expect(record.reload.status).not_to eq('discovering')
    end

    it 'NAO mexe na que acabou de comecar, que so precisa de tempo' do
      # Arrange — a descoberta completa leva ~25 s; a margem e de dez minutos
      record = travel_to(1.minute.ago) { connection(status: 'discovering') }

      # Act
      described_class.perform_now

      # Assert
      expect(record.reload.status).to eq('discovering')
    end

    # Auditoria da conexão, 05/11/2026, achado 17: re-sincronizar sem varrer devolvia `ready` sem
    # capacidades nem formulários, e toda cotação de auto era recusada.
    it 'refaz a varredura da que ficou presa em discovering' do
      # Arrange
      record = travel_to(30.minutes.ago) { connection(status: 'discovering') }

      # Act
      described_class.perform_now

      # Assert
      expect(record.reload.status).to eq('ready')
      expect(record.last_capability_scan_at).to be_present
      expect(record.capabilities['products']).to be_present
      expect(record.quote_schema('auto')).to be_present
    end

    it 'não varre a que ficou presa em authenticating: ali o que morreu foi o login' do
      # Arrange
      record = travel_to(30.minutes.ago) { connection(status: 'authenticating') }

      # Act
      described_class.perform_now

      # Assert
      expect(record.reload.status).to eq('ready')
      expect(record.last_capability_scan_at).to be_nil
    end

    it 'vale para os tres estados de passagem, e so para eles' do
      # Arrange / Assert
      expect(Autonomia::Insurance::Connection::TRANSIENT_STATUSES)
        .to contain_exactly('provisioning', 'authenticating', 'discovering')
    end
  end
end
