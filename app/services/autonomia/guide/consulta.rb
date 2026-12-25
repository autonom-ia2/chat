# O Guia consultando a plataforma inteira, como quem perguntou (issue #533, 2ª volta).
#
# A primeira versão tinha cinco assuntos escritos à mão, e cobertura de cinco
# assuntos nunca vira cobertura da plataforma. Aqui o catálogo é DERIVADO das
# rotas de leitura da API da conta — as mesmas 268 que a interface usa — do mesmo
# jeito que o mapa do Guia passou a sair do roteador.
#
# O que sustenta isso com segurança não é uma lista minha, é o critério do
# Rodrigo: **o que a pessoa vê na tela, a IA vê; o que ela não vê, a IA não vê.**
# Por isso a consulta roda como o usuário, pelo mesmo caminho da interface, e
# herda Pundit, papel, funções personalizadas e isolamento de conta. Chave de
# integração continua fora porque a própria API a devolve mascarada.
#
# Só leitura: escrever é outra fatia, com confirmação (#536).
class Autonomia::Guide::Consulta
  class Recusada < StandardError; end

  # Rotas que pedem identificador que o Guia não tem como adivinhar ficam fora do
  # catálogo oferecido ao modelo: sem o id, a chamada só produziria erro. O
  # parâmetro no roteador começa com dois pontos — basta procurar o caractere.
  PARAMETRO = ':'.freeze

  # Resposta certa e sem corpo: nenhuma ligação tocando agora, por exemplo.
  VAZIA = 'Li, e não há nada aqui agora.'.freeze

  # Quanto cabe numa leitura, quando o chamador não diz. Quem lê por ferramenta
  # passa um teto bem menor, porque a saída de uma ferramenta tem limite próprio.
  # O número e o porquê dele moram no `Resumo`, que é quem corta.
  TETO_PADRAO = ::Autonomia::Guide::Resumo::MAX_TEXTO

  # `acoes`: de quem é o catálogo. Os apps conectados têm o deles (`Mcp::Plataforma::Acoes`).
  def initialize(account:, user:, account_user: nil, acoes: ::Autonomia::Guide::Acoes)
    @acoes = acoes
    @account = account
    @user = user
    @account_user = account_user || account&.account_users&.find_by(user_id: user&.id)
  end

  # O que o modelo pode pedir, em linguagem de rota: 'inboxes', 'labels',
  # 'crm/pipelines'. Deriva do roteador, então nasce completo e cresce sozinho.
  # O que fica de fora do Guia, e por quê, está em `ForaDaLeitura`; os apps conectados têm a lista deles.
  def catalogo
    @catalogo ||= Rails.application.routes.routes.filter_map do |rota|
      next unless rota.verb.to_s == 'GET'

      recurso = ::Autonomia::Guide::Rotas.recurso(rota.path.spec.to_s.sub('(.:format)', ''))
      recurso unless @acoes.fora_da_leitura?(recurso)
    end.uniq.sort
  end

  # Executa a leitura como o usuário e devolve o corpo já enxuto, pronto para
  # virar contexto. Nunca levanta para o chamador: erro vira recusa explicada.
  #
  # `parametros` preenche o `:id` de rotas como 'contacts/:id'. Antes essas rotas
  # ficavam fora do catálogo, e isso tirava 145 das 270 leituras da plataforma: o
  # Guia listava suas caixas e não conseguia abrir nenhuma.
  # `campos` é a lista de campos que quem chamou quer de cada item — sem ela, a
  # lista vem enxuta por forma. Existe porque o Guia passou a ler por
  # FERRAMENTA (#568): quem não sabe o que quer recebe uma amostra e o catálogo
  # de campos, e pede de novo dizendo o que quer. Antes eu adivinhava aqui
  # dentro, e adivinhar errado custou a resposta "pelo menos 6 conversas" para
  # quem tem 47.
  #
  # `teto` é o orçamento DESTA chamada. Ele é do chamador porque a saída de uma
  # ferramenta tem um limite próprio (`Tools::Bound::MAX_OUTPUT_CHARS`), e
  # estourar esse limite corta JSON no meio.
  #
  # `trecho`: o item e a parte de um texto comprido (`TextosLongos`).
  def ler(recurso, parametros = {}, filtros = {}, campos: nil, teto: TETO_PADRAO, trecho: {}) # rubocop:disable Metrics/ParameterLists
    recurso, caminho, enviados = entender(recurso, parametros, filtros)
    resposta = requisitar(caminho, {}, enviados)
    return indisponivel(recurso, resposta.codigo) unless resposta.codigo.to_i == 200

    resumir = ->(corpo) { ::Autonomia::Guide::Resumo.new(corpo: corpo, campos: campos, teto: teto, trecho: trecho, filtros: enviados) }
    return resumir.call(resposta.corpo).texto unless outras_paginas?(recurso, enviados, campos, trecho)

    com_as_paginas_seguintes(resposta.corpo, caminho, enviados, resumir, trecho)
  rescue Recusada => e
    e.message
  rescue StandardError => e
    # A mensagem e o começo da pilha vão junto de propósito. Em 21/09/2026 este
    # log registrou só a classe, e um `NoMethodError` de uma linha — `each_key`
    # num Array — derrubou a leitura de conversas inteira disfarçado de "não
    # consegui ler agora". Custou uma rodada inteira de revisão para achar.
    Rails.logger.error(
      "[autonomia][guide][consulta] account=#{@account&.id} recurso=#{recurso} #{e.class}: #{e.message}\n" \
      "#{Array(e.backtrace).first(5).join("\n")}"
    )
    "Não consegui ler #{recurso} agora."
  end

  # A resposta crua da mesma leitura, como o usuário: código e corpo, sem resumo. É o que a vigia do
  # Guia mede (#935). Levanta `Recusada` quando a leitura não é da conta.
  def ler_cru(recurso, parametros = {})
    requisitar(montar_caminho(recurso, parametros), {}, com_o_periodo(recurso, sobras(recurso, parametros)))
  end

  # A resposta da leitura, inteira e em JSON, para quem precisa dos itens e não de um texto (#936,
  # tarefas longas). Mesmo caminho e mesma permissão de `ler`; recusa com o motivo legível.
  def json(recurso, parametros = {}, filtros = {})
    resposta = requisitar(montar_caminho(recurso, parametros), filtros, com_o_periodo(recurso, sobras(recurso, parametros)))
    raise Recusada, indisponivel(recurso, resposta.codigo) unless resposta.codigo.to_i == 200

    JSON.parse(resposta.corpo.to_s)
  rescue JSON::ParserError
    raise Recusada, "Não consegui ler #{recurso} agora."
  end

  # A frase que recusa parâmetro que a leitura não lê, com os que ela lê; nil quando segue (#942).
  # A plataforma ignora o parâmetro que não conhece e responde 200: o Guia pediu conversas sem
  # responsável há uma hora, recebeu todas, e não tinha como saber. Quem diz o que cada leitura lê é o
  # código, pelo gerador dos formatos. A vigia usa a mesma conferência ao ser criada.
  def parametros_recusados(recurso, parametros, filtros = {})
    limpo = recurso.to_s.strip.delete_prefix('/')
    ::Autonomia::Guide::Formatos.recusa_da_leitura(limpo, sobras(limpo, parametros).keys | filtros_enviados(filtros).keys)
  end

  private

  # -> [recurso, caminho, o que vai como filtro], ou `Recusada` com a frase que o modelo lê.
  def entender(recurso, parametros, filtros)
    pedida = ::Autonomia::Guide::LeituraPedida.new(recurso, parametros, catalogo: catalogo)
    caminho = montar_caminho(pedida.recurso, pedida.parametros, parecidas: pedida.parecidas)
    recusa = parametros_recusados(pedida.recurso, pedida.parametros, filtros)
    raise Recusada, recusa if recusa

    enviados = sobras(pedida.recurso, pedida.parametros).merge(filtros_enviados(filtros))
    [pedida.recurso, caminho, com_o_periodo(pedida.recurso, enviados)]
  end

  def com_o_periodo(recurso, enviados) = ::Autonomia::Guide::PeriodoDosRelatorios.preencher(recurso.to_s, enviados, @account)

  # Quem disse os campos quer a lista toda, da página pedida em diante; quem disse o item, a página em que ele estiver.
  # A `parte` seguinte de uma lista é da página que não coube. Leitura sem lista conhecida de parâmetros pode ter página:
  # a que não tem devolve os mesmos itens, e para ali.
  def outras_paginas?(recurso, enviados, campos, trecho)
    return false if trecho[:item].present? ? enviados.key?('page') : campos.blank? || trecho[:parte].to_i > 1

    aceitos = ::Autonomia::Guide::Formatos.leituras.dig(recurso, 'parametros')
    aceitos.nil? || aceitos.include?('page')
  end

  # As páginas seguintes vêm na mesma leitura, enquanto couberem. Com `item`, só até a página em que ele está.
  def com_as_paginas_seguintes(corpo, caminho, enviados, resumir, trecho)
    ::Autonomia::Guide::PaginasSeguintes.new(corpo: corpo, filtros: enviados, resumir: resumir, item: trecho[:item],
                                             primeira: enviados['page'])
                                        .texto { |pagina| requisitar(caminho, {}, enviados.merge('page' => pagina.to_s)) }
  end

  # Isto vira texto que o modelo repassa para a pessoa, então não pode ser um
  # número de status HTTP. 404 e 403 aqui quase sempre significam a mesma coisa
  # para quem está perguntando: o recurso não está ligado nesta conta, ou o
  # perfil dela não alcança. Os outros são falha nossa, e o número fica no log.
  def indisponivel(recurso, codigo)
    return VAZIA if codigo.to_i == 204

    Rails.logger.warn("[autonomia][guide][consulta] account=#{@account&.id} recurso=#{recurso} http=#{codigo}")

    case codigo.to_s
    # Recurso desligado na conta.
    when '404' then "Isto não está disponível nesta conta: #{recurso}."
    # Ligado, mas fora do alcance do perfil de quem perguntou. Dizer que "não
    # está disponível" faria a pessoa achar que precisa contratar o que já tem.
    #
    # 401 está aqui porque é o que esta aplicação devolve quando o Pundit nega:
    # `render_unauthorized` responde `:unauthorized`. Eu tinha tratado só o 403,
    # que nunca chega — e negativa de permissão caía no genérico, fazendo quem
    # não tem acesso ouvir "deu erro, tente de novo".
    when '401', '403' then "O perfil de quem perguntou não tem acesso a isto: #{recurso}."
    else "Não consegui ler #{recurso} agora."
    end
  end

  # O caminho é sempre montado com o id DESTA conta, e cada `:id` vira um
  # segmento escapado — valor vindo do modelo nunca entra como pedaço de rota.
  def montar_caminho(recurso, parametros, parecidas: [])
    limpo = recurso.to_s.strip.delete_prefix('/')
    raise Recusada, nao_sei(parecidas) unless catalogo.include?(limpo)

    valores = (parametros || {}).transform_keys(&:to_s)
    segmentos = limpo.split('/').map do |segmento|
      next segmento unless segmento.start_with?(PARAMETRO)

      chave = segmento.delete_prefix(PARAMETRO)
      valor = valores[chave].to_s.strip
      raise Recusada, "Para isso eu preciso saber qual #{chave}." if valor.blank?

      CGI.escape(valor)
    end

    ::Autonomia::Guide::Rotas.caminho(@account.id, segmentos)
  end

  def nao_sei(parecidas)
    ['Não sei consultar isso.', ("O que existe parecido: #{parecidas.join(', ')}." if parecidas.any?)].compact.join(' ')
  end

  # A chamada sai com o token do próprio usuário: é o mecanismo oficial da API e
  # é o que garante que a resposta seja exatamente a que ele receberia na tela.
  # O token nunca é registrado em log.
  # A conversa entra e sai pelo número da tela (`NumeroDaConversa`, #4082), e o arquivo de link assinado sai como texto
  # (`ArquivoDaTela`): é por aqui que passa toda leitura, e nenhuma leva o link.
  def requisitar(caminho, filtros, sobras)
    numero = ::Autonomia::Guide::NumeroDaConversa.new(@account)
    enviados = numero.no_pedido(caminho, sobras.merge(filtros_enviados(filtros)))
    resposta = ::Autonomia::Guide::ChamadaInterna.new(user: @user).chamar(:get, caminho, filtros: enviados)
    resposta.corpo = numero.na_leitura(caminho, resposta.corpo)
    resposta.corpo = ::Autonomia::Guide::ArquivoDaTela.new(@account).na_leitura(caminho, resposta.corpo) if resposta.codigo.to_i == 200
    resposta
  end

  def filtros_enviados(filtros)
    (filtros || {}).transform_keys(&:to_s).slice(*%w[status page sort]).compact
  end

  # O parâmetro que não preenche um `:` do caminho segue como filtro da leitura,
  # do jeito que o painel manda: o kanban lê `?pipeline_id=`. Antes ele era
  # jogado fora calado (#593) — o Guia pediu o kanban do funil 10, recebeu o do
  # funil 8, e não tinha como saber. Só valor simples ou lista deles (duas
  # etiquetas); o caminho continua sendo montado com o id desta conta.
  def sobras(recurso, parametros)
    (parametros || {}).transform_keys(&:to_s).except(*do_caminho(recurso)).select { |_chave, valor| vai_como_filtro?(valor) }
                      .transform_values { |valor| valor.is_a?(Array) ? valor.map(&:to_s) : valor.to_s }
  end

  # Lista vazia não é filtro: a plataforma a leria como "nenhuma etiqueta serve" e não traria nada.
  def vai_como_filtro?(valor)
    valores = valor.is_a?(Array) ? valor : [valor]
    valores.any? && valores.all? { |um| um.is_a?(String) || um.is_a?(Integer) }
  end

  def do_caminho(recurso)
    recurso.to_s.split('/').select { |segmento| segmento.start_with?(PARAMETRO) }
           .map { |segmento| segmento.delete_prefix(PARAMETRO) }
  end
end
