require 'rails_helper'

RSpec.describe Autonomia::Insurance::Connections::Sync do
  let(:account) { create(:account) }

  before { enable_test_encryption! }

  def connection(password: 'segredo')
    Autonomia::Insurance::Connection.create!(account: account, username: 'c@x.com', password: password)
  end

  it 'authenticates, scans capabilities and marks the connection ready' do
    result = described_class.new(connection, connector: Autonomia::Insurance::Connector::Mock.new).call

    expect(result.status).to eq('ready')
    expect(result.external_account_label).to be_present
    expect(result.capabilities['products'].size).to eq(3)
    expect(result.last_capability_scan_at).to be_present
    expect(result.last_error).to be_nil
  end

  # Aconteceu em produção em 04/09/2026: o connector devolveu um payload VÁLIDO dizendo `degraded`,
  # o código tratou como sucesso e zerou `last_error`. A tela mostrou "conectado com alertas" sem
  # dizer qual alerta, o banco não guardou nada, e não houve como diagnosticar depois.
  # Payload bem-formado com status ruim NÃO é sucesso.
  # O `Sync` abre (ou reusa) a sessão ANTES de perguntar o status — mudou na #331. Um double que só
  # conhece `connection_status` estoura em `open_session`, então o helper cobre as duas pontas.
  def connector_answering(status_payload)
    instance_double(Autonomia::Insurance::Connector::Mock,
                    open_session: { 'platform' => 'agger', 'data' => { 'token' => 'x' },
                                    'expires_at' => 3.hours.from_now.utc.iso8601 },
                    connection_status: status_payload)
  end

  # ENTREGA 2: a varredura traz junto o `quote/schema` de auto e o guarda na conexão — é de onde a
  # ferramenta de cotação monta o formulário do especialista sem chamar o adapter a cada turno.
  describe 'o schema de auto na varredura' do
    def connector_pronto(quote_schema:)
      dobro = instance_double(Autonomia::Insurance::Connector::Mock,
                              open_session: { 'platform' => 'agger', 'data' => { 'token' => 'x' },
                                              'expires_at' => 3.hours.from_now.utc.iso8601 },
                              connection_status: { 'status' => 'ready', 'account_label' => 'CORRETORA X' },
                              capabilities: { 'products' => [], 'scanned_at' => Time.current.iso8601 })
      allow(dobro).to receive(:quote_schema, &quote_schema)
      dobro
    end

    it 'guarda o schema que o adapter respondeu, por produto' do
      schema = { 'product' => 'auto', 'ramo' => '31', 'campos' => [{ 'campo' => 'vehicle.plate', 'tipo' => 'texto' }] }
      connector = connector_pronto(quote_schema: ->(provider:, product:) { { 'provider' => provider, 'pedido' => product }.merge(schema) })

      conexao = connection

      described_class.new(conexao, connector: connector).call

      expect(conexao.reload.quote_schema('auto')).to include('campos' => schema['campos'], 'pedido' => 'auto')
      expect(connector).to have_received(:quote_schema).with(provider: 'agger', product: 'auto')
    end

    it 'adapter mudo na varredura não apaga o schema que já havia' do
      conexao = connection
      conexao.update!(metadata: { 'quote_schemas' => { 'auto' => { 'campos' => [{ 'campo' => 'antigo' }] } } })
      connector = connector_pronto(quote_schema: ->(**) { raise Autonomia::Insurance::Connector::Error.new(:unavailable, 'mudo') })

      described_class.new(conexao, connector: connector).call

      expect(conexao.reload.status).to eq('ready')
      expect(conexao.quote_schema('auto')).to eq('campos' => [{ 'campo' => 'antigo' }])
    end

    it 'adapter mudo em auto não apaga o schema de outro produto' do
      conexao = connection
      conexao.update!(metadata: { 'quote_schemas' => { 'vida' => { 'campos' => [{ 'campo' => 'segurado.nome' }] } } })
      connector = connector_pronto(quote_schema: ->(**) { raise Autonomia::Insurance::Connector::Error.new(:unavailable, 'mudo') })

      described_class.new(conexao, connector: connector).call

      expect(conexao.reload.quote_schema('vida')).to eq('campos' => [{ 'campo' => 'segurado.nome' }])
    end

    # A varredura leva segundos (capacidades + schema), e nesse tempo o polling de cotação escreve
    # no mesmo jsonb por outra instância da linha. A escrita da varredura tem de partir do que está
    # no banco NAQUELE momento — dentro do lock —, não do retrato de antes das chamadas.
    it 'grava o schema sem apagar o que outro escritor gravou enquanto o adapter respondia' do
      conexao = connection
      connector = connector_pronto(quote_schema: lambda { |**|
        Autonomia::Insurance::Connection.find(conexao.id).merge_metadata!('insurers_pending_auth' => { '4' => 'HDI' })
        { 'campos' => [{ 'campo' => 'vehicle.plate' }] }
      })

      described_class.new(conexao, connector: connector).call

      metadata = conexao.reload.metadata
      expect(metadata['insurers_pending_auth']).to eq('4' => 'HDI')
      expect(metadata.dig('quote_schemas', 'auto')).to eq('campos' => [{ 'campo' => 'vehicle.plate' }])
    end
  end

  # CHAT#591: a varredura guarda o schema de CADA ramo ativo no mapa da corretora, não só o de auto —
  # é dele que sai o formulário do especialista de cada ramo. Uma chamada por produto.
  describe 'o schema de cada ramo ativo na varredura' do
    def produto(slug, enabled:)
      { 'product' => slug, 'enabled' => enabled, 'insurers' => [] }
    end

    def connector_com_mapa(produtos, &)
      dobro = instance_double(Autonomia::Insurance::Connector::Mock,
                              open_session: { 'platform' => 'agger', 'data' => { 'token' => 'x' },
                                              'expires_at' => 3.hours.from_now.utc.iso8601 },
                              connection_status: { 'status' => 'ready', 'account_label' => 'CORRETORA X' },
                              capabilities: { 'products' => produtos, 'scanned_at' => Time.current.iso8601 })
      allow(dobro).to receive(:quote_schema, &)
      dobro
    end

    it 'busca uma vez cada ramo ativo, e auto sempre; ramo desligado não é buscado' do
      connector = connector_com_mapa([produto('residencial', enabled: true), produto('vida', enabled: true),
                                      produto('bike', enabled: false)]) { |product:, **| { 'campos' => [{ 'campo' => "#{product}.x" }] } }
      conexao = connection

      described_class.new(conexao, connector: connector).call

      expect(conexao.reload.metadata['quote_schemas'].keys).to match_array(%w[auto residencial vida])
      expect(conexao.quote_schema('residencial')).to eq('campos' => [{ 'campo' => 'residencial.x' }])
      %w[auto residencial vida].each do |slug|
        expect(connector).to have_received(:quote_schema).with(provider: 'agger', product: slug).once
      end
      expect(connector).not_to have_received(:quote_schema).with(provider: 'agger', product: 'bike')
    end

    it 'adapter mudo num ramo não apaga o schema guardado dele nem impede os outros' do
      conexao = connection
      conexao.update!(metadata: { 'quote_schemas' => { 'vida' => { 'campos' => [{ 'campo' => 'antigo' }] } } })
      connector = connector_com_mapa([produto('residencial', enabled: true), produto('vida', enabled: true)]) do |product:, **|
        raise Autonomia::Insurance::Connector::Error.new(:unavailable, 'mudo') if product == 'vida'

        { 'campos' => [{ 'campo' => "#{product}.novo" }] }
      end

      described_class.new(conexao, connector: connector).call

      expect(conexao.reload.status).to eq('ready')
      expect(conexao.quote_schema('vida')).to eq('campos' => [{ 'campo' => 'antigo' }])
      expect(conexao.quote_schema('residencial')).to eq('campos' => [{ 'campo' => 'residencial.novo' }])
    end

    it 'com o mock, guarda o schema de residencial gerado do adapter, e vida (que o mock não tem) fica de fora' do
      conexao = described_class.new(connection, connector: Autonomia::Insurance::Connector::Mock.new).call

      expect(conexao.quote_schema('residencial')['campos']).to eq(Autonomia::Insurance::Connector::Mock::SCHEMA_RESIDENCIAL['campos'])
      expect(conexao.metadata['quote_schemas'].keys).to match_array(%w[auto residencial])
    end
  end

  it 'keeps the reason when the portal answers with a degraded status' do
    # Arrange
    connector = connector_answering({ 'status' => 'degraded',
                                      'reason' => 'protocol: unexpected login payload' })

    # Act
    result = described_class.new(connection, connector: connector).call

    # Assert
    expect(result.status).to eq('degraded')
    expect(result.last_error).to include('unexpected login payload')
    expect(result.last_capability_scan_at).to be_nil # não descobre capacidades de conexão ruim
  end

  it 'records something even when the adapter sends no reason' do
    # Arrange — adapter antigo, sem o campo. "status degraded" ainda é pista; vazio não é.
    connector = connector_answering({ 'status' => 'degraded' })

    # Act / Assert
    expect(described_class.new(connection, connector: connector).call.last_error).to include('degraded')
  end

  it 'clears the reason once the connection is healthy again' do
    # Arrange — conexão que já falhou antes; o erro velho não pode ficar na tela para sempre
    stale = connection
    stale.update!(last_error: 'protocol: erro antigo')

    # Act
    result = described_class.new(stale, connector: Autonomia::Insurance::Connector::Mock.new).call

    # Assert
    expect(result.status).to eq('ready')
    expect(result.last_error).to be_nil
  end

  it 'translates connector errors into status + last_error without raising' do
    result = described_class.new(connection(password: 'invalid'), connector: Autonomia::Insurance::Connector::Mock.new).call

    expect(result.status).to eq('auth_required')
    expect(result.last_error).to include('auth_required')
    expect(result.capabilities).to eq({})
  end

  it 'maps unavailable/timeout to offline and protocol to degraded' do
    stub = Class.new(Autonomia::Insurance::Connector::Client) do
      def initialize(kind)
        super()
        @kind = kind
      end

      def open_session(**) = raise(Autonomia::Insurance::Connector::Error.new(@kind, 'boom'))
    end
    # Uma conexão por erro: a recusa de um login fica visível por 30 s para a mesma credencial, e a
    # segunda chamada na mesma linha herdaria a primeira (`Session::RECUSA_VISIVEL`).
    expect(described_class.new(connection, connector: stub.new(:timeout)).call.status).to eq('offline')
    outra = Autonomia::Insurance::Connection.create!(account: create(:account), username: 'c@x.com', password: 'segredo')
    expect(described_class.new(outra, connector: stub.new(:protocol)).call.status).to eq('degraded')
  end

  it 'never raises: unknown status, non-hash payload and unexpected errors all become degraded' do
    weird = Class.new(Autonomia::Insurance::Connector::Client) do
      def initialize(payload)
        super()
        @payload = payload
      end

      # A sessão abre normalmente; o payload esquisito vem do status, que é onde o Sync valida.
      def open_session(**)
        { 'platform' => 'agger', 'data' => { 'token' => 'x' }, 'expires_at' => 3.hours.from_now.utc.iso8601 }
      end

      def connection_status(**)
        raise 'boom' if @payload == :raise

        @payload
      end
    end
    record = connection

    expect(described_class.new(record, connector: weird.new({ 'status' => 'weird' })).call.status).to eq('degraded')
    expect(record.last_error).to include('unknown status')
    expect(described_class.new(record, connector: weird.new('nope')).call.status).to eq('degraded')
    expect(described_class.new(record, connector: weird.new(:raise)).call.status).to eq('degraded')
    expect(record.last_error).to eq('unexpected: RuntimeError')
  end

  it 'keeps e-mails and tokens out of last_error' do
    leaky = Class.new(Autonomia::Insurance::Connector::Client) do
      def open_session(**)
        raise Autonomia::Insurance::Connector::Error.new(
          :auth_required,
          'auth failed for corretora@exemplo.com.br token eyJhbGciOiJIUzI1NiJ9abcdefghijklmnopqrstuvwxyz'
        )
      end
    end

    result = described_class.new(connection, connector: leaky.new).call

    expect(result.status).to eq('auth_required')
    expect(result.last_error).to start_with('auth_required')
    expect(result.last_error).not_to include('corretora@exemplo.com.br')
    expect(result.last_error).not_to include('eyJ')
  end

  # Auditoria da conexão, 05/11/2026: depois de um erro a tela mostrava o diagnóstico da verificação
  # anterior (`last_failure` nil, de quando estava tudo bem) e não pedia ação a ninguém.
  describe 'a falha do erro chega ao diagnóstico' do
    def recusando(failure)
      Class.new(Autonomia::Insurance::Connector::Client) do
        define_method(:open_session) do |**|
          raise Autonomia::Insurance::Connector::Error.new(:auth_required, 'recusada', { 'failure' => failure })
        end
      end.new
    end

    it 'grava a falha classificada pelo adapter, e a tela passa a pedir a senha' do
      failure = { 'cause' => 'credential_rejected', 'actor' => 'broker', 'retryable' => false }

      result = described_class.new(connection, connector: recusando(failure)).call

      expect(result.reload.status).to eq('auth_required')
      expect(result.last_failure).to eq(failure)
    end

    it 'apaga a falha antiga quando o erro não traz classificação' do
      record = connection
      record.update!(metadata: { 'last_failure' => { 'cause' => 'antiga' }, 'commission_percent' => 12 })
      sem_classificacao = Class.new(Autonomia::Insurance::Connector::Client) do
        def open_session(**) = raise(Autonomia::Insurance::Connector::Error.new(:unavailable, 'fora'))
      end.new

      result = described_class.new(record, connector: sem_classificacao).call

      expect(result.reload.status).to eq('offline')
      expect(result.last_failure).to be_nil
      expect(result.metadata['commission_percent']).to eq(12)
    end

    # #3955: a recusa no login deixava os "Detalhes para o suporte" todos em "Ainda não conferido", ou com as
    # camadas da checagem anterior.
    it 'grava as camadas da falha no acesso, sem guardar o retrato anterior' do
      record = connection
      record.update!(metadata: { 'layers' => { 'runtime' => 'ok', 'platform_auth' => 'ok', 'insurer_auth' => 'ok' } })
      failure = { 'cause' => 'access_blocked', 'actor' => 'autonomia', 'layer' => 'platform_auth', 'retryable' => true }

      result = described_class.new(record, connector: recusando(failure)).call

      expect(result.reload.layers).to eq('runtime' => 'ok', 'platform_auth' => 'failed', 'insurer_auth' => 'unknown',
                                         'product_support' => 'unknown', 'risk' => 'unknown')
    end

    def varredura_que_falha(details)
      connector = connector_answering({ 'status' => 'ready', 'layers' => { 'runtime' => 'ok', 'platform_auth' => 'ok' } })
      allow(connector).to receive(:capabilities)
        .and_raise(Autonomia::Insurance::Connector::Error.new(:timeout, 'lento', details))
      connector
    end

    it 'falha na varredura mantém o acesso que a mesma checagem provou' do
      failure = { 'cause' => 'integration_outdated', 'actor' => 'autonomia', 'layer' => 'product_support' }

      result = described_class.new(connection, connector: varredura_que_falha({ 'failure' => failure })).call

      expect(result.reload.layers).to include('platform_auth' => 'ok', 'product_support' => 'failed', 'risk' => 'unknown')
    end

    it 'varredura que falha sem classificação não apaga o acesso provado' do
      result = described_class.new(connection, connector: varredura_que_falha({})).call

      expect(result.reload.layers).to include('runtime' => 'ok', 'platform_auth' => 'ok', 'insurer_auth' => 'unknown')
    end

    it 'login que falha sem classificação não afirma camada nenhuma' do
      record = connection
      record.update!(metadata: { 'layers' => { 'runtime' => 'ok', 'platform_auth' => 'ok' } })

      result = described_class.new(record, connector: recusando('texto solto')).call

      expect(result.reload.layers.values.uniq).to eq(['unknown'])
    end

    it 'registra no log a mudança de estado, com a causa e sem texto do portal' do
      failure = { 'cause' => 'credential_rejected', 'actor' => 'broker', 'retryable' => false }
      record = connection
      record.update!(status: 'ready')
      allow(Rails.logger).to receive(:info).and_call_original

      described_class.new(record, connector: recusando(failure)).call

      expect(Rails.logger).to have_received(:info).with(
        a_string_including('"evento":"insurance.connection.status"', '"de":"ready"', '"para":"auth_required"',
                           '"causa":"credential_rejected"')
      )
      expect(Rails.logger).not_to have_received(:info).with(a_string_including('recusada'))
    end

    it 'continua devolvendo a conexão no erro, e ignora failure que não seja Hash' do
      result = described_class.new(connection, connector: recusando('texto solto')).call

      expect(result).to be_a(Autonomia::Insurance::Connection)
      expect(result.reload.status).to eq('auth_required')
      expect(result.last_failure).to be_nil
    end

    it 'apaga a falha antiga num erro inesperado' do
      record = connection
      record.update!(metadata: { 'last_failure' => { 'cause' => 'credential_rejected', 'actor' => 'broker' } })
      quebrado = Class.new(Autonomia::Insurance::Connector::Client) do
        def open_session(**) = raise('boom')
      end.new

      result = described_class.new(record, connector: quebrado).call

      expect(result.reload.status).to eq('degraded')
      expect(result.last_failure).to be_nil
    end

    it 'não registra nada quando o estado não muda' do
      record = connection
      record.update!(status: 'ready')
      allow(Rails.logger).to receive(:info).and_call_original

      described_class.new(record, connector: connector_answering({ 'status' => 'ready' }), scan_capabilities: false).call

      expect(Rails.logger).not_to have_received(:info).with(a_string_including('insurance.connection.status'))
    end
  end

  it 'skips the connector entirely without credentials' do
    empty = Autonomia::Insurance::Connection.create!(account: account)
    expect(described_class.new(empty, connector: nil).call.status).to eq('not_configured')
  end

  # CRITÉRIO 1.1 — a falha que não é do corretor não vira pedido de senha.
  #
  # O caminho que faltava: sessão perdida chega como PAYLOAD DE SUCESSO (HTTP 200 com o motivo
  # dentro), e não como exceção. O `with_fresh_session` só reage a exceção, então este caso passava
  # direto e gravava `auth_required` — o estado que a tela traduz em "confira o usuário e a senha".
  # Em 05/09/2026 isso custou duas trocas de senha que estavam corretas.
  describe 'sessão perdida (1.1)' do
    def connector_que_perde_a_sessao(depois:)
      respostas = [
        { 'status' => 'degraded',
          'failure' => { 'cause' => 'session_lost', 'actor' => 'nobody', 'retryable' => true },
          'reason' => 'session_lost: GET /cfg/corretora -> 403' },
        depois
      ]
      instance_double(Autonomia::Insurance::Connector::Mock,
                      open_session: { 'platform' => 'agger', 'data' => { 'token' => 'x' },
                                      'expires_at' => 3.hours.from_now.utc.iso8601 },
                      capabilities: { 'products' => [], 'scanned_at' => Time.current.iso8601 })
        .tap { |dobro| allow(dobro).to receive(:connection_status) { respostas.shift } }
    end

    # A renovação vale para sessão REUSADA, que é o caso do 1.1: o portal recusou o que guardamos.
    def conexao_com_sessao_guardada
      connection.tap { |conexao| conexao.store_session!({ 'token' => 'guardada' }, expires_at: 3.hours.from_now) }
    end

    it 'renova a sessão e usa o resultado da segunda tentativa' do
      # Arrange
      connector = connector_que_perde_a_sessao(
        depois: { 'status' => 'ready', 'account_label' => 'CORRETORA X' }
      )

      # Act
      result = described_class.new(conexao_com_sessao_guardada, connector: connector, scan_capabilities: false).call

      # Assert
      expect(result.status).to eq('ready')
      expect(result.last_error).to be_nil
    end

    it 'nunca grava auth_required por causa de sessão perdida' do
      # Arrange — a segunda tentativa também não vai bem, mas ainda assim não é culpa da credencial
      connector = connector_que_perde_a_sessao(
        depois: { 'status' => 'degraded',
                  'failure' => { 'cause' => 'session_lost', 'actor' => 'nobody' },
                  'reason' => 'session_lost: de novo' }
      )

      # Act
      result = described_class.new(conexao_com_sessao_guardada, connector: connector, scan_capabilities: false).call

      # Assert
      expect(result.status).not_to eq('auth_required')
      expect(result.last_failure['actor']).to eq('nobody')
    end

    it 'tenta UMA vez: insistir só multiplica login no portal' do
      # Arrange
      connector = connector_que_perde_a_sessao(
        depois: { 'status' => 'degraded', 'failure' => { 'cause' => 'session_lost', 'actor' => 'nobody' } }
      )

      # Act
      described_class.new(conexao_com_sessao_guardada, connector: connector, scan_capabilities: false).call

      # Assert
      expect(connector).to have_received(:connection_status).twice
    end

    # Revisão do Bloco C: uma sessão que acabou de nascer e já voltou recusada não melhora com outro
    # login — o portal devolveria a mesma. Um login só.
    it 'não renova uma sessão aberta nesta mesma sincronização' do
      # Arrange — nada guardado: o Sync abre a sessão, e o portal a recusa no payload
      connector = connector_que_perde_a_sessao(depois: { 'status' => 'ready' })

      # Act
      result = described_class.new(connection, connector: connector, scan_capabilities: false).call

      # Assert
      expect(connector).to have_received(:open_session).once
      expect(connector).to have_received(:connection_status).once
      expect(result.last_failure['cause']).to eq('session_lost')
    end
  end

  # CRITÉRIOS 1.2 e 1.6 — o diagnóstico estruturado sobrevive até a tela.
  describe 'diagnóstico gravado' do
    it 'guarda camadas e evidência, e limpa a falha quando volta a ficar boa' do
      # Arrange
      camadas = { 'runtime' => 'ok', 'platform_auth' => 'ok', 'insurer_auth' => 'unknown',
                  'product_support' => 'unknown', 'risk' => 'unknown' }
      evidencia = { 'check' => 'session_probe', 'at' => '2026-09-05T17:02:00.000Z',
                    'outcome' => 'ok', 'detail' => 'GET /cfg/corretora' }
      connector = connector_answering({ 'status' => 'ready', 'account_label' => 'CORRETORA X',
                                        'layers' => camadas, 'evidence' => evidencia })

      # Act
      result = described_class.new(connection, connector: connector, scan_capabilities: false).call

      # Assert
      expect(result.layers).to eq(camadas)
      expect(result.last_evidence['detail']).to eq('GET /cfg/corretora')
      expect(result.last_failure).to be_nil
    end

    it 'não apaga o resto de metadata ao gravar o diagnóstico' do
      # Arrange — a comissão da corretora mora no mesmo jsonb
      conexao = connection
      conexao.update!(metadata: { 'commission_percent' => 12.5 })
      connector = connector_answering({ 'status' => 'ready', 'account_label' => 'X',
                                        'layers' => { 'runtime' => 'ok' } })

      # Act
      described_class.new(conexao, connector: connector, scan_capabilities: false).call

      # Assert
      expect(conexao.reload.metadata['commission_percent']).to eq(12.5)
    end
  end

  # Achado 9 da auditoria (05/11/2026): resposta de falha não traz `session_expires_at`, e gravar nil
  # fazia placa, CEP, atividade e proposta perderem a sessão viva até o próximo login.
  describe 'o prazo da sessão' do
    it 'não é apagado por uma resposta que não traz o prazo' do
      # Arrange — sessão viva gravada; o portal responde degraded sem prazo
      conexao = connection
      prazo = 2.hours.from_now.change(usec: 0)
      conexao.store_session!({ 'token' => 'viva' }, expires_at: prazo)
      connector = connector_answering({ 'status' => 'degraded', 'reason' => 'algo' })

      # Act
      described_class.new(conexao, connector: connector, scan_capabilities: false).call

      # Assert
      expect(conexao.reload.session_expires_at).to eq(prazo)
      expect(conexao.session_live?).to be(true)
    end

    it 'é trocado quando a resposta traz um prazo novo' do
      # Arrange
      conexao = connection
      conexao.store_session!({ 'token' => 'viva' }, expires_at: 2.hours.from_now)
      novo = 3.hours.from_now.change(usec: 0)
      connector = connector_answering({ 'status' => 'ready', 'session_expires_at' => novo.utc.iso8601 })

      # Act
      described_class.new(conexao, connector: connector, scan_capabilities: false).call

      # Assert
      expect(conexao.reload.session_expires_at).to eq(novo)
    end
  end

  # Revisão do Bloco C: a tela (espera de 10 s) que esgota a espera pelo login de outro processo não
  # apaga o diagnóstico que estava gravado — ele ainda é o fato mais recente.
  it 'mantém o diagnóstico quando só esgotou a espera pelo login de outro processo' do
    # Arrange
    conexao = connection
    conexao.update!(status: 'offline', metadata: { 'last_failure' => { 'cause' => 'sessions_full', 'actor' => 'broker' } })
    Redis::LockManager.new.lock("autonomia:insurance:connection:#{conexao.id}:login", 95)
    sync = described_class.new(conexao, connector: Autonomia::Insurance::Connector::Mock.new, espera_do_login: 0.seconds)

    # Act
    sync.call

    # Assert
    expect(conexao.reload.status).to eq('offline')
    expect(conexao.last_failure).to eq('cause' => 'sessions_full', 'actor' => 'broker')
  ensure
    Redis::LockManager.new.unlock("autonomia:insurance:connection:#{conexao.id}:login")
  end

  # Achados do revisor em 05/09/2026. Os tres sao regressoes possiveis, nao hipoteses.
  describe 'escrita concorrente e redacao' do
    it 'nao apaga o que o polling de cotacao acabou de gravar no mesmo metadata' do
      # Arrange — a conexao ja tem sessao VIVA. Sem isso o Sync abre uma sob `with_lock`, e esse
      # lock recarrega a linha por tabela, mascarando a corrida que este exemplo existe para pegar.
      conexao = connection
      conexao.store_session!({ 'token' => 'x' }, expires_at: 3.hours.from_now)
      conexao.update!(metadata: { 'commission_percent' => 12.5 })
      velha = Autonomia::Insurance::Connection.find(conexao.id) # retrato de antes
      connector = connector_answering({ 'status' => 'ready', 'account_label' => 'X',
                                        'layers' => { 'runtime' => 'ok' } })

      # Act — a cotacao registra a pendencia; so entao o healthcheck, que carregou antes, termina
      conexao.record_insurers_pending_auth!({ '5' => 'Allianz' }, resolvidas: [])
      described_class.new(velha, connector: connector, scan_capabilities: false).call

      # Assert
      recarregada = conexao.reload
      expect(recarregada.insurers_pending_auth&.dig('codes')).to eq(['5'])
      expect(recarregada.layers).to eq({ 'runtime' => 'ok' })
      expect(recarregada.metadata['commission_percent']).to eq(12.5)
    end

    it 'redige e-mail e token tambem nos campos estruturados, e nao so no last_error' do
      # Arrange — o adapter ja redige, mas a regua nao pode depender disso: e a mesma resposta que
      # motivou o `sanitize` do `last_error`, e vai para a mesma tela.
      connector = connector_answering(
        { 'status' => 'degraded',
          'failure' => { 'cause' => 'integration_outdated',
                         'detalhe' => 'recusado para corretora@exemplo.com.br' },
          'evidence' => { 'check' => 'login', 'outcome' => 'failed',
                          'detail' => 'token abcdefghijklmnopqrstuvwxyz0123456789' } }
      )

      # Act
      result = described_class.new(connection, connector: connector, scan_capabilities: false).call

      # Assert
      expect(result.last_failure.to_s).not_to include('corretora@exemplo.com.br')
      expect(result.last_evidence.to_s).not_to include('abcdefghijklmnopqrstuvwxyz0123456789')
      expect(result.last_evidence['check']).to eq('login')
    end
  end

  # Achado da segunda revisao. Status e diagnostico gravados em transacoes separadas abrem uma
  # janela em que a tela le `ready` com o `failure` anterior — e e o `failure` que decide se ela
  # pede a senha de volta. Seria a mesma contradicao do incidente: conectado e "confira sua senha"
  # lado a lado.
  #
  # A janela nao da para observar de fora sem thread; o que da para afirmar e o invariante que a
  # fecha: `apply_status!` grava a linha UMA vez.
  it 'grava status e diagnostico numa transacao so' do
    # Arrange
    conexao = connection
    conexao.store_session!({ 'token' => 'x' }, expires_at: 3.hours.from_now)
    conexao.merge_metadata!('last_failure' => { 'cause' => 'session_lost', 'actor' => 'nobody' })
    connector = connector_answering({ 'status' => 'ready', 'account_label' => 'X',
                                      'layers' => { 'runtime' => 'ok' } })
    updates = 0
    assinatura = ActiveSupport::Notifications.subscribe('sql.active_record') do |*, dados|
      sql = dados[:sql].to_s
      updates += 1 if sql.start_with?('UPDATE') && sql.include?('autonomia_insurance_connections')
    end

    # Act
    described_class.new(conexao, connector: connector, scan_capabilities: false).call

    # Assert — `mark!(authenticating)` e uma; `apply_status!` tem que ser a outra, e so
    ActiveSupport::Notifications.unsubscribe(assinatura)
    expect(updates).to eq(2)
    expect(conexao.reload.status).to eq('ready')
    expect(conexao.last_failure).to be_nil
  end

  # Auditoria da conexão, 05/11/2026, achado 3. Toda checagem de 30 minutos gravava `authenticating`
  # antes de falar com o portal, e as ferramentas da Lia só enxergam conexão que serve (`usable?`):
  # o turno que caía na janela dizia ao cliente que a corretora não tinha conectado o AGGER.
  describe 'a checagem não esconde a conexão das ferramentas' do
    # O status gravado no banco NO MOMENTO em que o portal é consultado.
    def connector_que_anota(estados, conexao)
      dobro = connector_answering({ 'status' => 'ready', 'account_label' => 'X' })
      allow(dobro).to receive(:connection_status) do
        estados << conexao.class.find(conexao.id).status
        { 'status' => 'ready', 'account_label' => 'X' }
      end
      dobro
    end

    it 'conexão pronta continua pronta enquanto o portal responde' do
      # Arrange
      conexao = connection
      conexao.update!(status: 'ready')
      estados = []

      # Act
      described_class.new(conexao, connector: connector_que_anota(estados, conexao), scan_capabilities: false).call

      # Assert
      expect(estados).to eq(['ready'])
      expect(conexao.reload.status).to eq('ready')
    end

    it 'conexão em varredura de configuração já varrida não passa por authenticating' do
      # Arrange
      conexao = connection
      conexao.update!(status: 'discovering', last_capability_scan_at: 1.day.ago)
      estados = []

      # Act
      described_class.new(conexao, connector: connector_que_anota(estados, conexao), scan_capabilities: false).call

      # Assert
      expect(estados).to eq(['discovering'])
    end

    it 'conexão que ainda não serve passa por authenticating, que é o que a tela mostra' do
      # Arrange
      conexao = connection
      estados = []

      # Act
      described_class.new(conexao, connector: connector_que_anota(estados, conexao), scan_capabilities: false).call

      # Assert
      expect(estados).to eq(['authenticating'])
      expect(conexao.reload.status).to eq('ready')
    end

    it 'o resultado da checagem é que tira a conexão pronta do ar' do
      # Arrange
      conexao = connection
      conexao.update!(status: 'ready')
      connector = connector_answering({ 'status' => 'degraded', 'reason' => 'portal lento' })

      # Act
      described_class.new(conexao, connector: connector, scan_capabilities: false).call

      # Assert
      expect(conexao.reload.status).to eq('degraded')
      expect(conexao.usable?).to be(false)
    end
  end

  # #3703, S3: desde quando a conexão está fora e quantas vezes seguidas a senha foi recusada. É daqui que a
  # tela tira "não responde desde as 8h00", o prazo para pedir ajuda e a terceira recusa.
  describe 'o acompanhamento da queda' do
    def recusando_senha
      failure = { 'cause' => 'credential_rejected', 'actor' => 'broker' }
      Class.new(Autonomia::Insurance::Connector::Client) do
        define_method(:open_session) do |**|
          raise Autonomia::Insurance::Connector::Error.new(:auth_required, 'recusada', { 'failure' => failure })
        end
      end.new
    end

    def fora_do_ar
      Class.new(Autonomia::Insurance::Connector::Client) do
        define_method(:open_session) { |**| raise Autonomia::Insurance::Connector::Error.new(:timeout, 'sem resposta') }
      end.new
    end

    it 'grava a hora da primeira falha e não a empurra nas tentativas seguintes' do
      # Arrange
      record = connection
      travel_to(Time.zone.parse('2026-12-11 08:00')) { described_class.new(record, connector: fora_do_ar).call }

      # Act
      travel_to(Time.zone.parse('2026-12-11 08:30')) { described_class.new(record.reload, connector: fora_do_ar).call }

      # Assert
      expect(Time.zone.parse(record.reload.fora_desde)).to eq(Time.zone.parse('2026-12-11 08:00'))
      expect(record.public_payload[:fora_desde]).to eq(record.fora_desde)
    end

    # A recusa de um login fica visível por `RECUSA_VISIVEL` para quem chega depois: cada tentativa nova
    # precisa passar desse prazo para chegar ao portal.
    def depois_da_recusa_visivel
      travel(Autonomia::Insurance::Connections::Session::RECUSA_VISIVEL + 1.second)
    end

    it 'conta só as recusas de senha, sem zerar numa falha de outro tipo no meio' do
      # Arrange
      record = connection
      described_class.new(record, connector: recusando_senha).call
      depois_da_recusa_visivel
      described_class.new(record.reload, connector: fora_do_ar).call
      depois_da_recusa_visivel

      # Act
      described_class.new(record.reload, connector: recusando_senha).call

      # Assert
      expect(record.reload.recusas_seguidas).to eq(2)
      expect(record.public_payload[:recusas_seguidas]).to eq(2)
    end

    it 'não conta de novo a recusa de outro login relançada para quem chegou depois' do
      # Arrange
      record = connection
      described_class.new(record, connector: recusando_senha).call

      # Act — dentro do prazo, o segundo nem chega ao portal: recebe a recusa do primeiro
      described_class.new(record.reload, connector: recusando_senha).call

      # Assert
      expect(record.reload.status).to eq('auth_required')
      expect(record.recusas_seguidas).to eq(1)
    end

    it 'zera as recusas quando o portal aceita a senha, mesmo com a conexão ainda fora por outro motivo' do
      # Arrange
      record = connection
      described_class.new(record, connector: recusando_senha).call
      depois_da_recusa_visivel
      connector = connector_answering({ 'status' => 'offline', 'reason' => 'portal fora' })

      # Act
      described_class.new(record.reload, connector: connector, scan_capabilities: false).call

      # Assert
      expect(record.reload.recusas_seguidas).to eq(0)
      expect(record.fora_desde).to be_present
    end

    it 'apaga os dois quando a conexão volta a ficar pronta' do
      # Arrange
      record = connection
      described_class.new(record, connector: recusando_senha).call
      depois_da_recusa_visivel

      # Act
      described_class.new(record.reload, connector: Autonomia::Insurance::Connector::Mock.new, scan_capabilities: false).call

      # Assert
      expect(record.reload.status).to eq('ready')
      expect(record.fora_desde).to be_nil
      expect(record.recusas_seguidas).to eq(0)
    end

    it 'não dá data nova à queda quando o status volta pronto e a varredura falha de novo' do
      # Arrange
      record = connection
      travel_to(Time.zone.parse('2026-12-11 08:00')) { described_class.new(record, connector: fora_do_ar).call }
      sem_varredura = connector_answering({ 'status' => 'ready', 'account_label' => 'X' })
      allow(sem_varredura).to receive(:capabilities).and_raise(Autonomia::Insurance::Connector::Error.new(:timeout, 'lento'))

      # Act
      travel_to(Time.zone.parse('2026-12-11 08:30')) { described_class.new(record.reload, connector: sem_varredura).call }

      # Assert
      expect(record.reload.status).to eq('offline')
      expect(Time.zone.parse(record.fora_desde)).to eq(Time.zone.parse('2026-12-11 08:00'))
    end

    it 'apaga a queda só depois que a varredura termina' do
      # Arrange
      record = connection
      travel_to(Time.zone.parse('2026-12-11 08:00')) { described_class.new(record, connector: fora_do_ar).call }

      # Act
      travel_to(Time.zone.parse('2026-12-11 08:30')) do
        described_class.new(record.reload, connector: Autonomia::Insurance::Connector::Mock.new).call
      end

      # Assert
      expect(record.reload.status).to eq('ready')
      expect(record.fora_desde).to be_nil
    end

    it 'marca a queda também quando só esgotou a espera pelo login de outro processo' do
      # Arrange
      record = connection
      Redis::LockManager.new.lock("autonomia:insurance:connection:#{record.id}:login", 95)
      sync = described_class.new(record, connector: Autonomia::Insurance::Connector::Mock.new, espera_do_login: 0.seconds)

      # Act
      sync.call

      # Assert
      expect(record.reload.status).to eq('offline')
      expect(record.fora_desde).to be_present
      expect(record.recusas_seguidas).to eq(0)
    ensure
      Redis::LockManager.new.unlock("autonomia:insurance:connection:#{record.id}:login")
    end

    it 'grava a queda também quando o portal responde com status de falha, sem exceção' do
      # Arrange
      connector = connector_answering({ 'status' => 'offline', 'reason' => 'portal fora' })

      # Act
      result = described_class.new(connection, connector: connector, scan_capabilities: false).call

      # Assert
      expect(result.reload.fora_desde).to be_present
      expect(result.recusas_seguidas).to eq(0)
    end
  end
end
