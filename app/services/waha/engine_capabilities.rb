# O que um motor WAHA com o conector customizado sabe mandar nativo (chat#1709, fase 2).
#
# Só motores listados em ENV `WAHA_RICH_NATIVE_ENGINES` (URLs separadas por vírgula; vazia por padrão = tudo sai em
# texto). A caixa WAHA comum usa o motor cuja URL (com a barra final) é o começo do `webhook_url` dela. O webhook da
# caixa sempre tem caminho (`<motor>/webhooks/chatwoot/...`): uma `webhook_url` igual à raiz do motor, sem barra, não
# casa com nenhum motor e a caixa fica em texto.
# O motor declara a capacidade em `GET <motor>/api/server/version`, no campo `autonomia.rich_native`:
#   { "autonomia": { "patch": "c2y-rich-1", "rich_native": ["options", "location", "contact"], "list_reply": true } }
# `options` só conta com `list_reply: true` (o conector devolve a escolha do cliente em `waha_list_reply`).
# c2y-rich-2 (fase 3) acrescenta `poll` (só com `poll_vote: true`) e as ações `reactions: true` / `edit: true`, lidas por
# `actions` (reagir e editar pelo painel).
# `device_read: true` e `history_import: true` são do conector, lidos por `signals`: ele avisa a leitura feita no celular
# (#2246) e entrega o histórico do período desconectado (#3326).
#
# NADA aqui faz HTTP na criação de mensagem nem na lista de conversas: `types` só LÊ o cache. Quem consulta o motor é
# o Waha::EngineCapabilitiesRefreshJob (cron a cada 5 min), que grava o resultado por CACHE_TTL (10 min: cobre duas
# rodadas com falha). Sem valor no cache (motor nunca lido, ou falhando há mais de CACHE_TTL) = nenhum tipo: tudo sai
# em texto.
# Todos os motores da lista usam a mesma chave do WAHA (`WAHA_API_KEY`, Waha::Config.api_key); motor com outra chave
# responde 401/403, que vai ao rastreador de erros com o nome do motor, no máximo uma vez por hora por motor.
module Waha::EngineCapabilities
  ENV_KEY = 'WAHA_RICH_NATIVE_ENGINES'.freeze
  VERSION_PATH = 'api/server/version'.freeze
  CACHE_TTL = 10.minutes
  # O HTTParty não tem tempo total: estes são o de conexão e o de leitura, cada um.
  OPEN_TIMEOUT = 2
  READ_TIMEOUT = 3
  UNAUTHORIZED = [401, 403].freeze
  UNAUTHORIZED_REPORT_TTL = 1.hour

  class Unauthorized < StandardError; end

  module_function

  # As URLs dos motores listados, cada uma com a barra final.
  def engines
    ENV.fetch(ENV_KEY, '').split(',').map(&:strip).compact_blank.map { |url| "#{url.chomp('/')}/" }
  end

  # O motor listado que serve este `webhook_url`, ou nil.
  def engine_for(webhook_url)
    url = webhook_url.to_s
    engines.find { |engine| url.start_with?(engine) }
  end

  # Os tipos (`Waha::RichNative::KINDS`) que o motor manda nativo, do cache. Sem valor = nenhum.
  def types(engine)
    return [] if engine.blank?

    Array(Rails.cache.read(cache_key(engine)))
  end

  def cache_key(engine)
    "waha/engine_capabilities/#{engine}"
  end

  # Lê o motor e grava por CACHE_TTL (inclusive "nenhum tipo", resposta válida de um motor sem o conector). Falha (sem
  # resposta, erro, status fora de 2xx) não grava: o valor anterior segue até expirar. Devolve os tipos lidos ou nil.
  def refresh!(engine)
    response = HTTParty.get("#{engine}#{VERSION_PATH}", headers: { 'X-Api-Key' => Waha::Config.api_key.to_s },
                                                        open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT)
    return refused(engine, response.code) unless response.success?

    remember!(engine, response.parsed_response)
  rescue StandardError => e
    Rails.logger.warn("[waha] engine capabilities unavailable engine=#{engine} #{e.class}")
    nil
  end

  # Grava por CACHE_TTL o que o motor declarou (tipos, ações, sinais e ligações) e devolve os tipos.
  def remember!(engine, body)
    types = declared(body)
    valores = { cache_key(engine) => types, actions_cache_key(engine) => declared_actions(body),
                signals_cache_key(engine) => declared_signals(body), calls_cache_key(engine) => declared_calls?(body),
                calls_features_cache_key(engine) => declared_calls_features(body) }
    valores.each { |key, value| Rails.cache.write(key, value, expires_in: CACHE_TTL) }
    types
  end

  # 401/403: o motor não aceita a chave do WAHA (todos os motores da lista precisam da mesma). Vai ao rastreador, no
  # máximo uma vez por hora por motor (o cron roda a cada 5 min).
  def refused(engine, status)
    Rails.logger.warn("[waha] engine capabilities refused engine=#{engine} status=#{status}")
    report_unauthorized(engine, status) if UNAUTHORIZED.include?(status)
    nil
  end

  def report_unauthorized(engine, status)
    return unless Rails.cache.write("waha/engine_capabilities/unauthorized/#{engine}", true,
                                    expires_in: UNAUTHORIZED_REPORT_TTL, unless_exist: true)

    ChatwootExceptionTracker.new(Unauthorized.new("WAHA engine #{engine} answered #{status} to the shared WAHA_API_KEY"))
                            .capture_exception
  end

  # `options` só com `list_reply: true`; `poll` só com `poll_vote: true` (o conector devolve o voto, c2y-rich-2); `event`
  # só com `event_response: true` (o conector devolve a resposta "Vou / Não vou", c2y-rich-3).
  def declared(body)
    autonomia = autonomia_block(body)
    return [] unless autonomia['rich_native'].is_a?(Array)

    types = Waha::RichNative::KINDS & autonomia['rich_native'].map(&:to_s)
    types -= ['options'] unless autonomia['list_reply'] == true
    types -= ['poll'] unless autonomia['poll_vote'] == true
    types -= ['event'] unless autonomia['event_response'] == true
    types
  end

  # Ações sobre mensagem já enviada que o conector leva ao motor (c2y-rich-2): `react` com `reactions: true` e `edit`
  # com `edit: true`.
  ACTION_FLAGS = { 'react' => 'reactions', 'edit' => 'edit' }.freeze

  def declared_actions(body)
    autonomia = autonomia_block(body)
    ACTION_FLAGS.filter_map { |action, flag| action if autonomia[flag] == true }
  end

  def autonomia_block(body)
    autonomia = body.is_a?(Hash) ? body['autonomia'] : nil
    autonomia.is_a?(Hash) ? autonomia : {}
  end

  # As ações (`declared_actions`) do motor, do cache. Sem valor = nenhuma.
  def actions(engine)
    return [] if engine.blank?

    Array(Rails.cache.read(actions_cache_key(engine)))
  end

  def actions_cache_key(engine)
    "waha/engine_capabilities/actions/#{engine}"
  end

  # O que o conector faz por conta própria. Não é ação de quem atende, por isso fica fora de `actions`, que a tela lê.
  SIGNALS = %w[device_read history_import].freeze

  def declared_signals(body)
    autonomia = autonomia_block(body)
    SIGNALS.select { |signal| autonomia[signal] == true }
  end

  # Os avisos (`declared_signals`) do motor, do cache. Sem valor = nenhum.
  def signals(engine)
    return [] if engine.blank?

    Array(Rails.cache.read(signals_cache_key(engine)))
  end

  def signals_cache_key(engine)
    "waha/engine_capabilities/signals/#{engine}"
  end

  # Ligações de voz pelo painel (#3502): o motor com C2Y_CALLS_ENABLED anuncia `autonomia.calls = "c2y-calls-1"`. A
  # versão não muda quando o motor aprende algo novo (trocar "c2y-calls-1" desligaria as ligações de quem já atende):
  # cada capacidade entra como texto em `autonomia.callsFeatures`. "hold" põe em espera e passa a ligação para um
  # colega (#3512); "place" liga para o cliente (#3509); "listen" deixa quem supervisiona ouvir a ligação (#3890). Um
  # motor antigo, sem a lista, segue atendendo.
  CALLS_PROTOCOL = 'c2y-calls-1'.freeze
  HOLD_FEATURE = 'hold'.freeze
  CALLS_FEATURE_PLACE = 'place'.freeze
  LISTEN_FEATURE = 'listen'.freeze

  def declared_calls?(body)
    autonomia_block(body)['calls'] == CALLS_PROTOCOL
  end

  # As capacidades extras das ligações (`callsFeatures`), só de quem atende ligações.
  def declared_calls_features(body)
    features = autonomia_block(body)['callsFeatures']
    return [] unless declared_calls?(body) && features.is_a?(Array)

    features.map(&:to_s).uniq
  end

  # As capacidades extras das ligações do motor, do cache. Sem valor = nenhuma.
  def calls_features(engine)
    return [] if engine.blank?

    Array(Rails.cache.read(calls_features_cache_key(engine)))
  end

  def calls_features_cache_key(engine)
    "waha/engine_capabilities/calls_features/#{engine}"
  end

  # O motor põe em espera e passa a ligação (#3512). Sem isso, os botões Espera e Passar não aparecem.
  def hold_calls?(engine)
    calls?(engine) && calls_features(engine).include?(HOLD_FEATURE)
  end

  # O motor liga para o cliente (#3509): atende ligações e anuncia "place". Sem isso, o botão Ligar não aparece.
  def outgoing_calls?(engine)
    calls?(engine) && calls_features(engine).include?(CALLS_FEATURE_PLACE)
  end

  # O motor deixa ouvir a ligação ao vivo (#3890): atende ligações e anuncia "listen". Sem isso, o Ouvir não aparece.
  def listen_calls?(engine)
    calls?(engine) && calls_features(engine).include?(LISTEN_FEATURE)
  end

  # O motor atende ligações, do cache. Sem valor = não.
  def calls?(engine)
    return false if engine.blank?

    Rails.cache.read(calls_cache_key(engine)) == true
  end

  def calls_cache_key(engine)
    "waha/engine_capabilities/calls/#{engine}"
  end
end
