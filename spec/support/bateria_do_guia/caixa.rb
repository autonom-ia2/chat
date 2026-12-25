# O caixa da bateria do Guia (#4081): o teto em dólar vale ANTES de cada chamada à OpenAI, não entre cenários.
#
# Antes, a soma vinha de Crm::AiUsageEvent, no fim de cada cenário. Ficavam de fora o juiz, a busca na web, os
# embeddings e a chamada que estourou o prazo (a OpenAI pode ter cobrado), e um cenário longo passava do teto inteiro.
# Aqui toda ida a api.openai.com reserva o pior custo dela; se a reserva não cabe no que resta, a chamada não sai.
# Quando a resposta volta, a reserva vira o custo real; sem resposta, a reserva fica contada como gasta.
# O que não tem tarifa conhecida ou limite de saída (modelo novo, outro endereço) também não sai.
#
# O Jev (Typesafe) fica fora: menos de US$ 0,01 na bateria inteira (docs/guia-operante/BATERIA.md).
class BateriaDoGuia::Caixa
  HOST = 'api.openai.com'.freeze
  # USD por 1M de tokens; a Crm::Ai::Pricing só tem os modelos de texto.
  EMBEDDINGS = { 'text-embedding-3-small' => 0.02, 'text-embedding-3-large' => 0.13 }.freeze
  # US$ 10 por mil buscas, mais o que a busca traz, cobrado como entrada (developers.openai.com/api/docs/pricing, 23/12/2026).
  BUSCA_NA_WEB = 0.01
  # A reserva. Saída: o limite que vai no próprio pedido (`LimiteDeSaida`), então a resposta não passa dela. Entrada: 2
  # bytes por token, e o português dá perto de 4. Busca na web: até dez buscas e o que elas trazem, com folga.
  BYTES_POR_TOKEN = 2.0
  #
  # O limite de saída era 16 mil, e a reserva dele prendia US$ 0,16 por ida. A maior saída das rodadas de dezembro/2026 teve
  # 1.046 tokens, com o raciocínio (#4082). Se um dia cortar, o placar diz: `vazio.corte`.
  SAIDA_MAXIMA = 4_000
  BUSCA_RESERVADA = 0.25
  # Contexto longo tem outra tarifa, que a Pricing não conhece: a chamada não sai.
  ENTRADA_MAXIMA = 200_000
  # Menos que isto não paga um cenário comum (até US$ 0,14, e a última ida ainda reserva perto de 0,45): o próximo é pulado.
  SALDO_MINIMO = 0.6
  # Do que a ferramenta recebeu, só o que diz para que serviu a ida (recurso, ação), nunca o conteúdo.
  ARGUMENTOS = %w[recurso acao pagina campo].freeze

  # Põe o limite de saída em toda chamada que não traz o seu: sem ele, uma resposta longa custaria mais que a reserva.
  module LimiteDeSaida
    private

    def post_responses(body, **)
      super({ max_output_tokens: SAIDA_MAXIMA }.merge(body), **)
    end
  end

  attr_reader :teto, :idas, :recusas

  def initialize(teto)
    @teto = teto.to_f
    @idas = []
    @recusas = []
    @abertas = {}.compare_by_identity
    @trava = Mutex.new
  end

  # Só quando a avaliação paga está ligada: o callback do WebMock vale para o processo inteiro.
  def ligar!
    Crm::Ai::ResponsesClient.prepend(LimiteDeSaida)
    WebMock.globally_stub_request { |pedido| autorizar(pedido) }
    WebMock.after_request(real_requests_only: true) { |pedido, resposta| lancar(pedido, resposta) }
    self
  end

  # nil deixa a chamada sair; um Hash é a resposta de recusa. 402 porque o ResponsesClient não tenta de novo.
  def autorizar(pedido)
    return if pedido.uri.host != HOST

    corpo = json(pedido.body)
    reserva = reserva_de(pedido.uri.path, corpo, pedido.body.to_s.bytesize)
    @trava.synchronize do
      motivo = motivo_da_recusa(reserva)
      next recusar(motivo) if motivo

      @abertas[pedido] = { reserva: reserva, comeco: agora, corpo: corpo }
      nil
    end
  end

  def lancar(pedido, resposta)
    @trava.synchronize do
      aberta = @abertas.delete(pedido)
      next if aberta.nil?

      @idas << ida(aberta, resposta)
    end
  end

  # O real das que voltaram mais a reserva das que não voltaram.
  def gasto
    idas.sum { |item| item[:custo] } + @abertas.values.sum { |aberta| aberta[:reserva] }
  end

  def sem_saldo?
    teto - gasto < SALDO_MINIMO
  end

  # De quem eram as chamadas que saíram e nunca tiveram resposta (prazo, conexão).
  def perdidas
    @abertas.values.map { |aberta| quem(aberta[:corpo]) }
  end

  # Onde o caixa está agora, para saber depois o que UM cenário gastou.
  def marca
    { idas: idas.size, gasto: gasto, perdidas: perdidas.size, recusas: recusas.size }
  end

  def desde(marca)
    { chamadas: idas.drop(marca[:idas]), custo: (gasto - marca[:gasto]).round(6), sem_resposta: perdidas.drop(marca[:perdidas]),
      recusas: recusas.drop(marca[:recusas]) }
  end

  private

  def motivo_da_recusa(reserva)
    return 'sem_tarifa' if reserva.nil?

    'teto' if gasto + reserva > teto
  end

  def recusar(motivo)
    @recusas << motivo
    { status: 402, headers: { 'Content-Type' => 'application/json' },
      body: { error: { message: "bateria: #{motivo}", type: 'bateria_do_guia', code: motivo } }.to_json }
  end

  def reserva_de(caminho, corpo, bytes)
    tokens = bytes / BYTES_POR_TOKEN
    case caminho
    when '/v1/embeddings' then EMBEDDINGS[corpo['model']]&.then { |tarifa| tokens * tarifa / 1_000_000 }
    when '/v1/responses' then reserva_da_resposta(corpo, tokens)
    end
  end

  def reserva_da_resposta(corpo, tokens)
    tarifa = Crm::Ai::Pricing.rate(corpo['model'])
    saida = corpo['max_output_tokens']
    return if tarifa == Crm::Ai::Pricing::ZERO_RATE || saida.nil? || tokens > ENTRADA_MAXIMA

    entrada = tokens * (tarifa[:cache_write] || tarifa[:input])
    ((entrada + (saida * tarifa[:output])) / 1_000_000) + (busca_na_web?(corpo) ? BUSCA_RESERVADA : 0)
  end

  def busca_na_web?(corpo)
    Array(corpo['tools']).any? { |ferramenta| ferramenta['type'] == 'web_search' }
  end

  def ida(aberta, resposta)
    corpo = aberta[:corpo]
    volta = json(resposta.body)
    status = Array(resposta.status).first.to_i
    tokens = Crm::Ai::UsageRecorder.extract_tokens(volta['usage'])
    { quem: quem(corpo), modelo: corpo['model'], status: status,
      ms: ((agora - aberta[:comeco]) * 1000).round, entrada: tokens[:input], cache: tokens[:cached], saida: tokens[:output],
      raciocinio: volta.dig('usage', 'output_tokens_details', 'reasoning_tokens'),
      **pedidos(volta), custo: custo(aberta, status, volta, tokens), **da_resposta(corpo, volta) }.compact
  end

  def da_resposta(corpo, volta)
    quem(corpo) == Autonomia::Guide::Chat::FEATURE ? { vazio: vazio(volta), manual: manual(corpo, volta) } : {}
  end

  # Por que esta ida do Guia não deu resposta nem pediu ferramenta: o corte, os itens que vieram e o que o modelo escreveu.
  # nil quando ela deu. `reply` é o campo da resposta do Guia.
  def vazio(volta)
    itens = saidas(volta).pluck('type')
    escrito = escrito(volta)
    return if itens.include?('function_call') || json(escrito)['reply'].present?

    { situacao: volta['status'], corte: volta.dig('incomplete_details', 'reason'), erro: volta.dig('error', 'code'), itens: itens,
      escrito: escrito }.compact
  end

  def escrito(volta)
    saidas(volta).select { |item| item['type'] == 'message' }.flat_map { |item| Array(item['content']).pluck('text') }.compact.join("\n")
  end

  # Quais trechos do manual a resposta diz ter usado, e em que posição eles foram (#4082): mostra se os primeiros bastariam.
  # Só na ida que responde. O modelo às vezes usa um trecho e esquece de dizer.
  def manual(corpo, volta)
    usados = json(escrito(volta))['used_snippet_ids']
    return if usados.nil?

    foram = trechos(corpo)
    { foram: foram.size,
      usados: foram.each_with_index.filter_map { |(id, titulo), indice| { posicao: indice + 1, titulo: titulo } if usados.include?(id) } }
  end

  # [[id, título do fluxo]], na ordem do pedido: cada trecho abre com "[#12] (fonte: ...)" e, embaixo, "### Título".
  def trechos(corpo)
    textos = Array(corpo['input']).flat_map { |item| Array(item['content']) }.grep(Hash).pluck('text').compact
    linhas = textos.find { |texto| texto.start_with?('[CONTEXTO]') }.to_s.lines(chomp: true)
    linhas.each_cons(2).filter_map do |marca, titulo|
      [marca.delete_prefix('[#').to_i, titulo.delete_prefix('### ')] if marca.start_with?('[#') && titulo.start_with?('### ')
    end
  end

  # Erro HTTP não é cobrado. Resposta 2xx sem `usage` conta pela reserva: não se inventa um número menor.
  def custo(aberta, status, volta, tokens)
    return 0.0 unless (200..299).cover?(status)
    return aberta[:reserva] if volta['usage'].blank?

    modelo = aberta[:corpo]['model']
    return tokens[:input] * EMBEDDINGS[modelo] / 1_000_000 if EMBEDDINGS.key?(modelo)

    Crm::Ai::UsageRecorder.cost_for(modelo, tokens) + (saidas(volta).count { |item| item['type'] == 'web_search_call' } * BUSCA_NA_WEB)
  end

  # A `feature` de quem chamou, que vem na chave de cache.
  def quem(corpo)
    corpo['prompt_cache_key'].to_s.split(':').first || 'embeddings'
  end

  def ferramentas_de(volta)
    saidas(volta).filter_map do |item|
      next 'web_search' if item['type'] == 'web_search_call'
      next if item['type'] != 'function_call'

      [item['name'], *json(item['arguments']).values_at(*ARGUMENTOS).compact_blank].join(' ')
    end
  end

  def pedidos(volta) = { ferramentas: ferramentas_de(volta), fora_da_lista: fora_da_lista(volta).presence }

  # As leituras pedidas que não existem no catálogo, já com a forma que o Guia corrige sozinho ("contacts/12"): separa o
  # erro de ler mal a lista do erro de conduta (#4082).
  def fora_da_lista(volta)
    pedidas = saidas(volta).select { |item| item['type'] == 'function_call' && item['name'] == 'ler_da_conta' }
    pedidas.map { |item| json(item['arguments'])['recurso'].to_s }.reject { |recurso| na_lista?(recurso) }
  end

  def na_lista?(recurso)
    @leituras ||= Autonomia::Guide::Consulta.new(account: nil, user: nil).catalogo
    @leituras.include?(Autonomia::Guide::LeituraPedida.new(recurso, {}, catalogo: @leituras).recurso)
  end

  def saidas(volta)
    Array(volta['output'])
  end

  def json(texto)
    lido = JSON.parse(texto.to_s)
    lido.is_a?(Hash) ? lido : {}
  rescue JSON::ParserError
    {}
  end

  def agora
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
