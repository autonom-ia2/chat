# Testa os IPs de um plano a partir do motor (#4278). A Webshare chama de válido um IP que o servidor do motor não alcança, e
# o número posto nele fica fora para sempre. Um por plano e por rodada: cada IP é testado uma vez, mesmo com vários números nele.
# Três respostas, e só uma delas mexe em alguma coisa:
# - responde;
# - não responde: duas tentativas sem resposta (SILENT_CODES) e, na mesma hora, testemunhas que respondem;
# - não sei: motor fora ou sem o teste, credencial recusada, resposta estranha, IP que um número conectado está usando, ou as
#   testemunhas também sem resposta. Vale o que valia antes do teste.
# Testemunhas: alguns IPs de números conectados e alguns livres. Os IPs de quem caiu não servem de medida: numa troca em massa
# da Webshare eles estão todos mortos, e a rede está boa. Quase todas as testemunhas mudas é Webshare ou rede fora:
# ninguém vai para a quarentena, sai um aviso e os testes da rodada param.
# O IP que não responde vai para a quarentena de 24 h, com motivo próprio, fora do teto das quarentenas por instabilidade.
# A credencial só passa daqui para o corpo do pedido ao motor.
class WhatsappProxy::Probe
  SILENT_CODES = %w[PROXY_TIMEOUT PROXY_CONNECTION_REFUSED PROXY_HOST_NOT_FOUND PROXY_DISCONNECTED].freeze
  # timeout: segundos por tentativa; rounds: levas de IPs novos por número; extras: IPs livres testados junto com o escolhido.
  # IP bom responde em menos de 1 s. SCREEN é a criação da caixa, dentro do pedido da pessoa: uma leva só, uns 4 s no pior caso.
  SCREEN = { timeout: 2, rounds: 1, extras: 2 }.freeze
  JOB = { timeout: 8, rounds: 5, extras: 4 }.freeze
  PARALLEL = 8
  WITNESSES = 5
  CONNECTED_WITNESSES = 3
  # Sem resposta nesta parte das testemunhas, ou mais: "quase todas".
  ALMOST_ALL = 0.8
  MAX_ENGINE_FAILURES = 3

  # sessions: a lista de sessões do motor, para saber quais IPs estão em uso por número conectado.
  def initialize(engine:, pool:, sessions:, pace: SCREEN)
    @engine = engine
    @pool = pool
    @pace = pace
    @hosts = Array(sessions).group_by { |session| WhatsappProxy::Server.host(session.dig('config', 'proxy', 'server')) }
    @answers = {}
    @silences = Hash.new(0)
    @engine_failures = 0
  end

  # Duas passadas no máximo: quem não respondeu é testado de novo, junto com as testemunhas.
  def test!(proxies)
    targets = proxies.uniq(&:address).reject { |proxy| known?(proxy) }
    ask(targets)
    silent = targets.select { |proxy| silent?(proxy) }
    confirm(silent) unless silent.empty? || closed?
  end

  # Não há mais o que perguntar sobre este IP nesta rodada.
  def known?(proxy)
    closed? || @answers.key?(proxy.address) || @silences[proxy.address] >= 2
  end

  def answers?(proxy)
    @answers[proxy.address] == :answers
  end

  def dead?(proxy)
    @credible == true && silent?(proxy) && @silences[proxy.address] >= 2 && !used_by_connected?(proxy)
  end

  private

  def confirm(silent)
    unheard = @credible.nil? ? witnesses.reject { |proxy| @answers.key?(proxy.address) } : []
    ask((silent + unheard).uniq(&:address))
    credible? ? quarantine(silent) : warn_almost_all
  end

  def closed?
    @engine_off || @credible == false
  end

  def silent?(proxy)
    !@answers.key?(proxy.address) && @silences[proxy.address].positive?
  end

  # Só HTTP dentro das threads: banco e Redis ficam na principal.
  def ask(proxies)
    proxies.each_slice(PARALLEL) do |slice|
      break if @engine_off

      results = slice.map { |proxy| Thread.new { request(proxy) } }.map(&:value)
      slice.zip(results) { |proxy, result| record(proxy, result) }
    end
  end

  def request(proxy)
    result = @engine.probe_proxy(proxy.to_session_config, timeout: @pace[:timeout])
    return :unknown unless result.is_a?(Hash)
    return :answers if result['ok'] == true

    error = result['error']
    error.is_a?(Hash) && SILENT_CODES.include?(error['code']) ? :silent : :unknown
  rescue Waha::Client::NotFound
    :no_test
  rescue StandardError
    :engine_failed
  end

  def record(proxy, result)
    @engine_failures += 1 if result == :engine_failed
    @engine_off = true if result == :no_test || @engine_failures >= MAX_ENGINE_FAILURES
    return @silences[proxy.address] += 1 if result == :silent

    @answers[proxy.address] = result == :answers ? :answers : :unknown
  end

  def witnesses
    @witnesses ||= begin
      connected = @pool.candidates.select { |proxy| used_by_connected?(proxy) }
      free = @pool.candidates.reject { |proxy| @hosts.key?(proxy.address) }
      (connected.sample(CONNECTED_WITNESSES) + free.sample(WITNESSES)).first(WITNESSES)
    end
  end

  def credible?
    return @credible unless @credible.nil?

    up = witnesses.count { |proxy| answers?(proxy) }
    down = witnesses.count { |proxy| silent?(proxy) }
    @credible = up.positive? && down < (up + down) * ALMOST_ALL
  end

  def used_by_connected?(proxy)
    @hosts.fetch(proxy.address, []).any? { |session| session['status'] == 'WORKING' }
  end

  def quarantine(silent)
    dead = silent.select { |proxy| dead?(proxy) }
    return if dead.empty?

    dead.each { |proxy| WhatsappProxy::Quarantine.no_answer!(proxy.address, @pool.name) }
    @pool.forget_quarantine!
  end

  # Motor que parou de responder no meio não é IP mudo: não avisa.
  def warn_almost_all
    return if @engine_off

    silent = @silences.keys.count { |address| !@answers.key?(address) }
    total = @silences.keys.union(@answers.keys).size
    WhatsappProxy::Alert.notify!('ips_sem_resposta', "plano #{@pool.name}: #{silent} de #{total} IPs testados do motor não responderam, " \
                                                     'nem as testemunhas: Webshare ou rede fora; nada em quarentena',
                                 level: :error, pool: @pool.name, count: silent, total: total)
  end
end
