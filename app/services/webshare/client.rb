require 'uri'

# Lista os proxies do plano da Webshare (API v2, modo direto) — #1516. A chave vem de WEBSHARE_API_KEY e só vai no
# cabeçalho do pedido: nunca em log, mensagem de erro ou inspect. A resposta traz usuário e senha de cada proxy; eles
# ficam só em memória (Webshare::Proxy).
# A conta tem vários planos; cada cliente lista um pool: :isp (Static Residential, proxy_subtype "isp") ou :datacenter
# (Proxy Server, proxy_subtype "default"). Vale o plano ativo daquele subtipo. WEBSHARE_ISP_PLAN_ID /
# WEBSHARE_DATACENTER_PLAN_ID só são aceitas se o id estiver entre os planos ativos daquele subtipo: o id muda quando a
# assinatura é editada na Webshare (14/10/2026: 11408796 → 14564104), e um id velho não pode deixar a stack sem pool —
# aí alerta e cai para a descoberta. O plano "residential" (rotativo, com franquia de banda) nunca serve.
class Webshare::Client
  class Error < StandardError; end

  HOST = 'proxy.webshare.io'.freeze
  LIST_URL = "https://#{HOST}/api/v2/proxy/list/?mode=direct&page_size=100".freeze
  PLANS_URL = "https://#{HOST}/api/v2/subscription/plan/".freeze
  REPLACED_URL = "https://#{HOST}/api/v2/proxy/list/replaced/?page_size=100".freeze
  PLAN_SUBTYPES = { isp: 'isp', datacenter: 'default' }.freeze
  PLAN_ID_ENVS = { isp: 'WEBSHARE_ISP_PLAN_ID', datacenter: 'WEBSHARE_DATACENTER_PLAN_ID' }.freeze
  TIMEOUT = 5
  # 20 páginas de 100 = 2.000 IPs: teto para um `next` defeituoso não virar laço.
  MAX_PAGES = 20

  attr_reader :pool

  # `timeout`: o prazo de cada pedido à Webshare (as consultas grátis, #2942, pedem menos que o padrão).
  def initialize(pool: :isp, api_key: ENV.fetch('WEBSHARE_API_KEY', ''), plan_id: nil, timeout: TIMEOUT)
    @pool = pool.to_sym
    @timeout = timeout
    raise ArgumentError, "pool desconhecido: #{pool}" unless PLAN_SUBTYPES.key?(@pool)

    @api_key = api_key.to_s.strip
    @configured_plan_id = (plan_id || ENV.fetch(PLAN_ID_ENVS.fetch(@pool), '')).to_s.strip.presence
  end

  def configured?
    @api_key.present?
  end

  # A lista inteira ou erro: nunca uma lista parcial (bateu MAX_PAGES com `next` ainda presente, ou o total recebido
  # difere do `count` da resposta) — com lista parcial, IP em uso pareceria sumido e seria trocado à toa.
  def proxies
    raise Error, 'webshare_api_key_missing' unless configured?

    results, expected = all_pages("#{LIST_URL}&plan_id=#{URI.encode_www_form_component(plan_id)}")
    raise Error, 'webshare_list_incomplete' if expected && results.size != expected

    results.map { |item| Webshare::Proxy.from_api(item) }
  end

  # As trocas que a Webshare fez neste plano (#3451): { endereço que saiu => [endereços que entraram] }, da mais antiga para
  # a mais nova (o mesmo IP pode sair mais de uma vez, se a Webshare o devolveu ao plano). A troca automática do plano
  # substitui o IP que fica sem responder; a fatia da stack segue o substituto (WhatsappProxy::Pool#slice). A lista
  # inteira ou erro, como em `proxies`: troca faltando deixaria IP trocado parecendo sumido, sem substituto.
  def replacements
    raise Error, 'webshare_api_key_missing' unless configured?

    results, expected = all_pages("#{REPLACED_URL}&plan_id=#{URI.encode_www_form_component(plan_id)}")
    raise Error, 'webshare_replaced_incomplete' if expected && results.size != expected

    results.sort_by { |item| [item['created_at'].to_s, item['id'].to_i] }.each_with_object({}) { |item, map| add_replacement(map, item) }
  end

  # Plano do pool: o ativo do subtipo, preferindo o id fixado por ENV quando ele ainda existe.
  def plan_id
    @plan_id ||= resolve_plan_id
  end

  def inspect
    "#<#{self.class.name} pool=#{@pool} configured=#{configured?}>"
  end

  private

  def add_replacement(map, item)
    from, to = item.values_at('proxy', 'replaced_with').map { |value| value.to_s.strip }
    (map[from] ||= []) << to if from.present? && to.present? && from != to
  end

  def resolve_plan_id
    plans = active_plans
    plan = configured_plan(plans) || plans.first
    raise Error, "webshare_plan_not_found pool=#{@pool}" if plan.nil?

    Rails.logger.info("[whatsapp_proxy] plano da Webshare pool=#{@pool} id=#{plan['id']} subtipo=#{plan['proxy_subtype']}")
    plan['id'].to_s
  end

  def active_plans
    subtype = PLAN_SUBTYPES.fetch(@pool)
    Array(fetch_page(PLANS_URL)['results']).select { |item| usable_plan?(item) && item['proxy_subtype'] == subtype }
  end

  # O plano fixado por ENV, se ainda é um plano ativo do subtipo; senão alerta e devolve nil (vale a descoberta).
  def configured_plan(plans)
    return if @configured_plan_id.nil?

    plans.find { |item| item['id'].to_s == @configured_plan_id }.tap { |plan| warn_stale_plan_id if plan.nil? }
  end

  def warn_stale_plan_id
    WhatsappProxy::Alert.notify!(
      'plano_configurado_inexistente',
      "#{PLAN_ID_ENVS.fetch(@pool)}=#{@configured_plan_id} não está entre os planos ativos #{PLAN_SUBTYPES.fetch(@pool)}; " \
      'usando o plano ativo do subtipo. Remova a variável.',
      level: :error, pool: @pool.to_s
    )
  end

  # Ativo (quando a API informa o estado) e nunca o residencial rotativo.
  def usable_plan?(plan)
    return false if plan['proxy_type'] == 'residential' || plan['proxy_subtype'] == 'residential'

    plan['status'].nil? || plan['status'] == 'active'
  end

  def all_pages(url)
    results = []
    expected = nil
    MAX_PAGES.times do
      page = fetch_page(url)
      expected ||= page['count']&.to_i
      results.concat(Array(page['results']))
      url = page['next'].presence
      return [results, expected] if url.nil?
    end
    raise Error, 'webshare_list_too_many_pages'
  end

  def fetch_page(url)
    ensure_webshare_url!(url)
    response = HTTParty.get(url, headers: { 'Authorization' => "Token #{@api_key}", 'Accept' => 'application/json' }, timeout: @timeout)
    raise Error, "webshare_list_failed status=#{response.code}" unless response.success?

    body = response.parsed_response
    raise Error, 'webshare_list_unexpected_body' unless body.is_a?(Hash)

    body
  rescue HTTParty::Error, SocketError, Net::OpenTimeout, Net::ReadTimeout, Errno::ECONNREFUSED, OpenSSL::SSL::SSLError,
         JSON::ParserError => e
    raise Error, "webshare_list_failed #{e.class}"
  end

  # A chave só segue para a própria Webshare, mesmo que o `next` da paginação aponte para outro lugar.
  def ensure_webshare_url!(url)
    uri = URI.parse(url)
    raise Error, 'webshare_unexpected_next_url' unless uri.scheme == 'https' && uri.host == HOST
  rescue URI::InvalidURIError
    raise Error, 'webshare_unexpected_next_url'
  end
end
