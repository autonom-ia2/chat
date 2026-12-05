# O motor do WhatsApp em memória, para os testes da conexão da caixa (#3326). Segue o que o motor 2026.9.2 (GOWS) faz:
# - gravar um App reinicia a sessão em execução, e ela mantém o login;
# - `start` em sessão que falhou não faz nada, e `restart` liga;
# - sem login, a sessão ligada espera um QR Code; `logout` tira o login e só religa a que estava em execução.
class WahaMotorFalso
  SEM_LOGIN = 'SCAN_QR_CODE'.freeze

  attr_reader :chamadas, :apps, :configs, :limites
  attr_accessor :fora, :app_nao_grava, :falha_ao_religar

  def initialize
    @sessoes = {}
    @apps = {}
    @configs = {}
    @chamadas = []
    @limites = []
  end

  def criar!(sessao, status: 'WORKING', login: sessao)
    @sessoes[sessao] = { status: status, login: login }
  end

  # O conector da caixa, como o painel o cria.
  def criar_app!(app_id, sessao, inbox)
    @apps[app_id] = { 'id' => app_id, 'session' => sessao, 'app' => 'chatwoot', 'enabled' => true,
                      'config' => { 'url' => 'https://painel.example', 'accountId' => inbox.account_id, 'inboxId' => inbox.id,
                                    'inboxIdentifier' => inbox.channel.identifier, 'outro' => { 'fica' => true } } }
  end

  def mudar!(sessao, status, login: @sessoes[sessao][:login])
    @sessoes[sessao] = { status: status, login: login }
  end

  def ler_qr!(sessao, numero)
    raise 'não há QR Code na tela' unless status(sessao) == SEM_LOGIN

    mudar!(sessao, 'WORKING', login: numero)
  end

  def status(sessao)
    @sessoes[sessao][:status]
  end

  # Alguém apagou a sessão direto no motor: os Apps dela vão junto.
  def apagar!(sessao)
    @sessoes.delete(sessao)
    @apps.reject! { |_, app| app['session'] == sessao }
  end

  def ligado?(app_id)
    @apps[app_id]['enabled']
  end

  # O que o Waha::Client oferece.
  def list_sessions(**)
    chamar(:list_sessions)
    @sessoes.keys.map { |nome| remota(nome) }
  end

  def get_session(sessao, **)
    chamar(:get_session)
    exigir!(sessao)
    remota(sessao)
  end

  def create_session(sessao, config:, apps:, **)
    chamar(:create_session)
    raise Waha::Client::Error.new('já existe', status: 422) if @sessoes.key?(sessao)

    @configs[sessao] = config
    criar!(sessao, status: SEM_LOGIN, login: nil)
    apps.each { |app| @apps[app[:id]] = app.deep_stringify_keys }
  end

  # Troca a configuração e o conjunto inteiro de apps da sessão, como o motor faz. Gravar reinicia a sessão em execução.
  def update_session(sessao, config:, apps:)
    chamar(:update_session)
    exigir!(sessao)
    @configs[sessao] = config
    @apps.reject! { |_, app| app['session'] == sessao }
    apps.each { |app| @apps[app[:id]] = app.deep_stringify_keys }
    ligar(sessao) unless status(sessao) == 'STOPPED'
  end

  def delete_session(sessao)
    chamar(:delete_session)
    exigir!(sessao)
    apagar!(sessao)
  end

  def qr_value(sessao)
    chamar(:qr_value)
    { 'value' => "qr-de-#{sessao}" }
  end

  # O motor só gera o código esperando a leitura, e só para um número (#3407 E13).
  def request_pairing_code(sessao, phone:)
    chamar(:request_pairing_code)
    raise Waha::Client::Error.new('fora da leitura', status: 422) unless status(sessao) == SEM_LOGIN

    { 'code' => "COD-#{phone.last(4)}" }
  end

  def start_session(sessao, **)
    chamar(:start_session)
    exigir!(sessao)
    ligar(sessao) if status(sessao) == 'STOPPED'
  end

  def restart_session(sessao)
    chamar(:restart_session)
    exigir!(sessao)
    ligar(sessao)
  end

  def logout_session(sessao)
    chamar(:logout_session)
    exigir!(sessao)
    @sessoes[sessao][:login] = nil
    ligar(sessao) unless status(sessao) == 'STOPPED'
  end

  def list_apps(sessao, **limite)
    chamar(:list_apps)
    @limites << limite
    @apps.values.select { |app| app['session'] == sessao }.map(&:deep_dup)
  end

  def get_app(app_id)
    chamar(:get_app)
    raise Waha::Client::NotFound.new('sem App', status: 404) unless @apps.key?(app_id)

    @apps[app_id].deep_dup
  end

  def update_app(app_id, app)
    chamar(:update_app)
    raise Waha::Client::Error.new('painel sem resposta', status: 500) if app_nao_grava

    @apps[app_id] = app.deep_dup
    ligar(app['session']) unless status(app['session']) == 'STOPPED'
    app
  end

  private

  def chamar(nome)
    @chamadas << nome
    raise Waha::Client::Error, 'motor fora' if fora
  end

  def exigir!(sessao)
    raise Waha::Client::NotFound.new('sem sessão', status: 404) unless @sessoes.key?(sessao)
  end

  def ligar(sessao)
    return @sessoes[sessao][:status] = 'FAILED' if falha_ao_religar

    @sessoes[sessao][:status] = @sessoes[sessao][:login] ? 'WORKING' : SEM_LOGIN
  end

  def remota(sessao)
    dados = @sessoes[sessao]
    dono = { 'id' => "#{dados[:login]}@c.us" } if dados[:login] && dados[:status] == 'WORKING'
    { 'name' => sessao, 'status' => dados[:status], 'me' => dono }
  end
end

# Uma caixa WAHA com a sessão e o conector no motor falso. O número é de exemplo.
RSpec.shared_context 'with motor do whatsapp' do
  let(:motor) { WahaMotorFalso.new }

  around do |example|
    with_modified_env(WAHA_API_URL: 'https://motor.example', WAHA_API_KEY: 'chave', WAHA_RECONEXAO_DO_MEMBRO_CONTAS: 'all',
                      FRONTEND_URL: 'https://painel.example') { example.run }
  end

  before do
    allow(Waha::Client).to receive(:new).and_return(motor)
    Redis::Alfred.delete(Waha::Conexoes::Conferencia::QUEDA_GERAL)
    Redis::Alfred.delete(Waha::Conexoes::ConferirJob::TRAVA)
  end

  def caixa_waha(account, numero: '5511900000001', nome: 'Vendas Centro', **no_motor)
    canal = create(:channel_api, account: account,
                                 additional_attributes: { 'provider' => 'waha', 'session' => numero, 'app_id' => "app_#{numero}" })
    motor.criar!(numero, **no_motor)
    motor.criar_app!("app_#{numero}", numero, canal.inbox)
    canal.inbox.tap { |inbox| inbox.update!(name: nome) }
  end

  # Outra caixa na mesma sessão, com o conector dela. O motor de hoje só aceita um por sessão: os dois juntos são de antes disso.
  def caixa_irma(inbox, nome:)
    sessao = inbox.channel.additional_attributes['session']
    canal = create(:channel_api, account: inbox.account,
                                 additional_attributes: { 'provider' => 'waha', 'session' => sessao, 'app_id' => "irma_#{sessao}" })
    motor.criar_app!("irma_#{sessao}", sessao, canal.inbox)
    canal.inbox.tap { |irma| irma.update!(name: nome) }
  end

  def membro_da(inbox, **atributos)
    create(:user, account: inbox.account, role: :agent, **atributos).tap { |user| create(:inbox_member, user: user, inbox: inbox) }
  end

  def conferir!
    Waha::Conexoes::Conferencia.new.perform
  end

  def aberta(inbox)
    Waha::Conexao.abertas.find_by!(inbox_id: inbox.id)
  end
end
