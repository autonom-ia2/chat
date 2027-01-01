# Testa os IPs de um plano a partir do motor (#4278). A Webshare chama de válido um IP que o servidor do motor não alcança, e
# o número posto nele fica fora para sempre. Um por plano e por rodada: cada IP é testado uma vez, mesmo com vários números nele.
# Três respostas, e só uma delas mexe em alguma coisa:
# - responde;
# - não responde: duas tentativas sem resposta (SILENT_CODES) e, junto com a segunda, testemunhas que respondem;
# - não sei: motor fora ou sem o teste, credencial recusada, resposta estranha, IP que um número conectado está usando, testemunhas
#   também sem resposta ou nenhuma testemunha. Vale o que valia antes do teste.
# Testemunhas: alguns IPs de números conectados e alguns livres. Os IPs de quem caiu não servem de medida: numa troca em massa
# da Webshare eles estão todos mortos, e a rede está boa.
# - Um conectado que responde basta: a rede está boa. Sem nenhum, valem os livres, e quase todos mudos é Webshare ou rede fora.
# - A prova vale só para a leva em que foi feita: cada leva seguinte pergunta de novo a quem já respondeu. Se a rede cair no meio da
#   rodada, ninguém mais é condenado, sai um aviso e os testes param. O que já estava provado fica.
# - Sem ninguém a quem perguntar (plano cheio, com todos fora), nada foi provado contra o IP nem contra a rede: sem aviso daqui.
# O IP que não responde vai para a quarentena de 24 h, com motivo próprio, fora do teto das quarentenas por instabilidade.
# A credencial só passa daqui para o corpo do pedido ao motor.
class WhatsappProxy::Probe
  SILENT_CODES = %w[PROXY_TIMEOUT PROXY_CONNECTION_REFUSED PROXY_HOST_NOT_FOUND PROXY_DISCONNECTED].freeze
  # timeout: segundos por tentativa; rounds: levas de IPs novos por número; extras: IPs livres testados junto com o escolhido.
  # IP bom responde em menos de 1 s. SCREEN é a criação da caixa, dentro do pedido da pessoa: uma leva só, uns 4 s no pior caso.
  SCREEN = { timeout: 2, rounds: 1, extras: 2 }.freeze
  JOB = { timeout: 8, rounds: 5, extras: 4 }.freeze
  # IPs por leva. As testemunhas saem junto com a segunda tentativa.
  PARALLEL = 8
  WITNESSES = 5
  CONNECTED_WITNESSES = 3
  # Testemunhas perguntadas de novo nas levas seguintes. Duas, para um soluço de uma delas não parar a rodada.
  WITNESSES_AGAIN = 2
  # Sem resposta nesta parte das testemunhas livres, ou mais: "quase todas".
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
    @condemned = Set.new
    @alive = []
    @engine_failures = 0
  end

  # Em levas, cada uma com a sua prova. Duas tentativas no máximo: quem não respondeu é testado de novo, junto com as testemunhas.
  def test!(proxies)
    proxies.uniq(&:address).reject { |proxy| known?(proxy) }.each_slice(PARALLEL) { |group| test_group(group) }
  end

  # Não há mais o que perguntar sobre este IP nesta rodada.
  def known?(proxy)
    closed? || @answers.key?(proxy.address) || @silences[proxy.address] >= 2
  end

  def answers?(proxy)
    @answers[proxy.address] == :answers
  end

  def dead?(proxy)
    @condemned.include?(proxy.address)
  end

  private

  def test_group(group)
    return if closed?

    ask(group)
    silent = group.select { |proxy| silent?(proxy) }
    confirm(silent) unless silent.empty? || closed?
  end

  # Testemunhas que não disseram nem uma coisa nem outra (ou nenhuma): não sei.
  def confirm(silent)
    asked = @alive.presence || witnesses(silent)
    heard = ask((silent + asked).uniq(&:address))
    judge(silent, *%i[answers silent].map { |result| asked.select { |proxy| heard[proxy.address] == result } }) unless closed?
  end

  def judge(silent, speaking, mute)
    return condemn(silent, speaking) if network_up?(speaking, mute)

    network_down! if mute.any?
  end

  def closed?
    @engine_off || @network_down
  end

  def silent?(proxy)
    !@answers.key?(proxy.address) && @silences[proxy.address].positive?
  end

  def silent_twice?(proxy)
    silent?(proxy) && @silences[proxy.address] >= 2
  end

  # Todos ao mesmo tempo; devolve a resposta de cada endereço. Só HTTP dentro das threads: banco e Redis ficam na principal.
  def ask(proxies)
    results = proxies.map { |proxy| Thread.new { request(proxy) } }.map(&:value)
    proxies.zip(results).to_h do |proxy, result|
      record(proxy, result)
      [proxy.address, result]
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

    @answers[proxy.address] = result == :answers ? :answers : :unknown unless answers?(proxy)
  end

  # Um IP não é testemunha de si mesmo.
  def witnesses(silent)
    connected = @pool.candidates.select { |proxy| used_by_connected?(proxy) }
    free = @pool.candidates.reject { |proxy| @hosts.key?(proxy.address) }
    chosen = (connected.sample(CONNECTED_WITNESSES) + free.sample(WITNESSES)).first(WITNESSES)
    chosen.map(&:address) == silent.map(&:address) && silent.one? ? [] : chosen
  end

  # Quem já respondeu antes, ou um número conectado: uma resposta basta. Só com os livres, conta quantos estão mudos.
  def network_up?(speaking, mute)
    return false if speaking.empty?
    return true if @alive.any? || speaking.any? { |proxy| used_by_connected?(proxy) }

    free_mute = mute.count { |proxy| !used_by_connected?(proxy) }
    free_mute < (speaking.size + free_mute) * ALMOST_ALL
  end

  def used_by_connected?(proxy)
    @hosts.fetch(proxy.address, []).any? { |session| session['status'] == 'WORKING' }
  end

  def condemn(silent, speaking)
    @alive = speaking.first(WITNESSES_AGAIN) if @alive.empty?
    dead = silent.select { |proxy| silent_twice?(proxy) && !used_by_connected?(proxy) }
    return if dead.empty?

    @condemned.merge(dead.map(&:address))
    dead.each { |proxy| WhatsappProxy::Quarantine.no_answer!(proxy.address, @pool.name) }
    @pool.forget_quarantine!
  end

  def network_down!
    @network_down = true
    silent = @silences.keys.count { |address| !@answers.key?(address) }
    total = @silences.keys.union(@answers.keys).size
    WhatsappProxy::Alert.notify!('ips_sem_resposta', "plano #{@pool.name}: #{silent} de #{total} IPs testados do motor não responderam, " \
                                                     'nem as testemunhas: Webshare ou rede fora; ninguém mais vai para a quarentena',
                                 level: :error, pool: @pool.name, count: silent, total: total)
  end
end
