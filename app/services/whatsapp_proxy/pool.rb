# Um plano da Webshare visto por esta stack (#1516): isp (Static Residential, Híbrido) ou datacenter (Proxy Server, WAHA).
# Cada stack usa só a sua fatia do plano: WEBSHARE_ISP_PROXY_ADDRESSES / WEBSHARE_DATACENTER_PROXY_ADDRESSES (IPs
# separados por vírgula). Fatia vazia = nenhum candidato (log de erro): sem ela as duas stacks disputariam o mesmo IP.
# Candidato: válido, do Brasil e dentro da fatia — nunca outro país, nunca fora da fatia, nunca reservado para outra
# integração (WEBSHARE_RESERVED_PROXY_ADDRESSES, ex.: o IP do Instagram), nem em quarentena.
# A troca automática da Webshare substitui o IP que fica sem responder (#3451): a fatia segue cada IP da env até o
# substituto atual, também em cadeia (A→B→C). O substituto é desta stack porque o IP que saiu era: ao montar a fatia da
# outra stack à mão, nunca incluir o substituto de um IP desta. IP da fatia que sumiu sem substituto vira alerta, com
# o tamanho do estrago (quantos ainda servem, livres e números presos nele).
class WhatsappProxy::Pool
  SLICE_ENVS = { 'isp' => 'WEBSHARE_ISP_PROXY_ADDRESSES', 'datacenter' => 'WEBSHARE_DATACENTER_PROXY_ADDRESSES' }.freeze
  # Até este tanto de IP livre na fatia, o IP sumido é urgente mesmo sem número preso nele.
  FEW_FREE = 1

  attr_reader :name

  def initialize(name, client: Webshare::Client.new(pool: name))
    @name = name.to_s
    @client = client
  end

  def configured?
    @client.configured?
  end

  # Uma busca por instância.
  def proxies
    @proxies ||= @client.proxies
  end

  # A Webshare respondeu este plano nesta instância (rodada)?
  def fetched?
    !@proxies.nil?
  end

  # Memorizado por instância (uma rodada ou uma atribuição): a fatia vazia alerta uma vez só.
  def candidates
    @candidates ||= if slice.empty?
                      WhatsappProxy::Alert.notify!('fatia_vazia', "#{SLICE_ENVS.fetch(@name)} vazia: plano #{@name} sem IP " \
                                                                  'para esta stack', level: :error, pool: @name)
                      []
                    else
                      proxies.select { |proxy| offerable?(proxy) }
                    end
  end

  def offerable?(proxy, ignore_quarantine: false)
    return false unless proxy.valid? && proxy.country_code.casecmp?('BR') && slice.include?(proxy.address)

    reserved.exclude?(proxy.address) && (ignore_quarantine || quarantined.exclude?(proxy.address))
  end

  # O IP ainda existe e serve, tirando a quarentena? (Número irmão num IP em quarentena não está "sem IP".)
  def serving_ignoring_quarantine?(address, port)
    !slice.empty? && proxies.any? { |proxy| proxy.address == address && proxy.port == port && offerable?(proxy, ignore_quarantine: true) }
  end

  def quarantined?(address)
    quarantined.include?(address)
  end

  # IPs da Webshare usados por outra integração (não por número de WhatsApp): nunca oferecidos, mesmo na fatia.
  def reserved
    @reserved ||= ENV.fetch('WEBSHARE_RESERVED_PROXY_ADDRESSES', '').split(',').map(&:strip).compact_blank
  end

  # IP em quarentena (derrubou um número) não serve para ninguém por 24 h.
  def quarantined
    @quarantined ||= WhatsappProxy::Quarantine.addresses
  end

  # A próxima consulta relê a quarentena (a reconciliação põe IP em quarentena no meio da rodada).
  def forget_quarantine!
    @quarantined = nil
    @candidates = nil
  end

  # A fatia em uso: a da env, com cada IP que saiu do plano trocado pelo substituto atual. Pede a lista do plano e a de
  # trocas (Webshare::Client::Error quando uma falha). Uma vez por instância, avisa do IP que sumiu sem substituto.
  def slice
    return @slice if @slice

    @slice = follow_replacements(env_slice)
    warn_missing_slice
    @slice
  end

  def env_slice
    @env_slice ||= ENV.fetch(SLICE_ENVS.fetch(@name), '').split(',').map(&:strip).compact_blank
  end

  private

  # Só IP que não está no plano segue a troca: IP que a Webshare devolveu ao plano continua sendo ele. Substituto que é de
  # outro uso desta stack (consultas grátis ou reservado) não entra: fica o IP que sumiu, e o alerta avisa.
  def follow_replacements(addresses)
    return addresses if addresses.empty?

    listed = proxies.to_set(&:address)
    replaced = @client.replacements
    followed = addresses.flat_map { |address| listed.include?(address) ? [address] : replacement_of(address, replaced, listed) }
    changed = (followed - addresses).size
    Rails.logger.info("[whatsapp_proxy] fatia #{SLICE_ENVS.fetch(@name)}: #{changed} substituto(s) de IP trocado pela Webshare") if changed.positive?
    followed.uniq
  end

  def replacement_of(address, replaced, listed)
    ends = current_addresses(address, replaced, listed, Set.new)
    blocked = ends & (reserved + lookup)
    return ends if blocked.empty?

    Rails.logger.warn("[whatsapp_proxy] fatia #{SLICE_ENVS.fetch(@name)}: substituto de IP trocado é de outro uso desta " \
                      "stack (#{blocked.join(', ')}); fica de fora")
    (ends - blocked).presence || [address]
  end

  # Cada troca até um IP do plano ou até o fim da cadeia (todos os substitutos, se o mesmo IP saiu mais de uma vez); um
  # laço (A→B→A) para no primeiro endereço repetido.
  def current_addresses(address, replaced, listed, seen)
    return [address] if listed.include?(address) || !replaced.key?(address) || !seen.add?(address)

    replaced[address].flat_map { |target| current_addresses(target, replaced, listed, seen) }
  end

  # IPs das consultas grátis desta stack (#2942): também do plano datacenter, nunca de número de WhatsApp.
  def lookup
    @lookup ||= ENV.fetch('WEBSHARE_LOOKUP_PROXY_ADDRESSES', '').split(',').map(&:strip).compact_blank
  end

  def warn_missing_slice
    return if @slice.empty?

    list = proxies
    missing = @slice - list.map(&:address)
    return if missing.empty?

    damage = damage_of(list, missing)
    WhatsappProxy::Alert.notify!('ip_da_fatia_sumiu',
                                 "#{missing.size} IP(s) da fatia #{SLICE_ENVS.fetch(@name)} sumiram do plano #{@name} sem " \
                                 "substituto (#{missing.join(', ')}); servem #{damage[:serving]}, livres #{damage[:free]}, " \
                                 "números presos neles #{damage[:stranded]}: confira a fatia desta stack",
                                 level: damage[:stranded].positive? || damage[:free] <= FEW_FREE ? :error : :warning,
                                 pool: @name, count: missing.size, **damage)
  end

  # Quantos IPs da fatia ainda servem, quantos estão livres (fora da tabela e da quarentena) e quantos números estão
  # presos nos IPs que sumiram.
  def damage_of(list, missing)
    serving = list.select { |proxy| offerable?(proxy, ignore_quarantine: true) }.map(&:address).uniq
    taken = WhatsappProxy::Assignment.where(pool: @name).where.not(proxy_address: nil).distinct.pluck(:proxy_address)
    { serving: serving.size, free: (serving - taken - quarantined).size,
      stranded: WhatsappProxy::Assignment.where(pool: @name, proxy_address: missing).count }
  end
end
