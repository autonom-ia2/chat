# #3543 — o site colado na base é lido inteiro: a página colada e as outras do mesmo site, abaixo do caminho colado
# (Site::Descoberta), até TETO_DE_PAGINAS páginas e TETO_DE_CARACTERES de texto, uma por vez e com educação
# (Site::Busca). O robots.txt não limita a leitura (decisão do Rodrigo, 10/12/2026: "ler mesmo assim").
#
# O site inteiro é 1 material. Cada página é uma seção de topo com o nome dela (o <title>, ou o h1; sem nenhum, a última
# parte do endereço como está), e todo bloco dela leva o `endereco`, que o corte por seção grava em cada trecho: o caminho
# fica "Site › Página › Seção".
#
# A página colada se lê como sempre (Link): se ela não abre, o material falha como hoje, com o passo de sempre na tela.
# Página de fora que não abre fica de fora (`caiu`), sem derrubar as outras, e é tentada de novo sozinha
# (NovaTentativaDoSiteJob), uma vez, na hora que o site pediu (Retry-After) ou em NOVA_TENTATIVA.
#
# Nenhuma página some (#3665): cada uma termina lida, de fora (teto), caída ou em `nao_lidas`, com o motivo (o endereço
# não existe, não é página, manda para outro lugar, ou a página não tem texto). Cada página é pedida pelo endereço como
# veio no link ou no sitemap (Enderecos.limpar, com a barra do fim); o normalizado é só a chave contra repetição.
#
# O que a tela lê sai em Source#site, gravado no `metadata['site']` com o "pronto". Contrato campo a campo no topo de
# app/javascript/dashboard/routes/dashboard/autonomia/agentes/utils/siteLido.js.
#
# Só no material da base de um agente (fora da Lia, do Guia e do cuidado dos comentários), com a flag rag_site_todo na
# conta. Desligada, o Link lê só a página colada, como antes.
class Autonomia::Agents::Knowledge::Processors::Site < Autonomia::Agents::Knowledge::Processors::Link
  FLAG = 'rag_site_todo'.freeze
  CHAVE = 'site'.freeze
  # Marca do NovaTentativaDoSiteJob: esta leitura é a nova tentativa, e a página que cair de novo fica com a pessoa.
  TENTATIVA_SOZINHA = 'tentativa_sozinha'.freeze
  TETO_DE_PAGINAS = 20
  # O motivo de `nao_lidas` da página que abriu sem texto; os outros vêm da busca (Site::Busca).
  SEM_TEXTO = 'sem_texto'.freeze
  TETO_DE_CARACTERES = 300_000
  # A leitura do site inteiro tem prazo: o que não deu tempo cai e entra na nova tentativa.
  PRAZO_DO_SITE = 5.minutes
  NOVA_TENTATIVA = 1.hour
  PAUSA_MINIMA = 1.minute
  PAUSA_MAXIMA = 24.hours
  ENDERECOS = Autonomia::Agents::Knowledge::Processors::Site::Enderecos
  BUSCA = Autonomia::Agents::Knowledge::Processors::Site::Busca
  DESCOBERTA = Autonomia::Agents::Knowledge::Processors::Site::Descoberta
  ARQUIVO_DO_LINK = Autonomia::Agents::Knowledge::Processors::ArquivoDoLink
  SUPERADA = Autonomia::Agents::Knowledge::Ingestor::Superseded

  def self.aplica?(source)
    site_da_base?(source) && agente_comum?(source.agent) && source.account&.feature_enabled?(FLAG) == true
  end

  def self.site_da_base?(source)
    source.is_a?(Autonomia::Agents::Source) && source.source_type == 'link' && source.kind_knowledge? && source.care_id.nil?
  end

  def self.agente_comum?(agente)
    agente.present? && agente.instrucao_mantida? != true && agente.config.to_h['system_key'].blank?
  end
  private_class_method :site_da_base?, :agente_comum?

  def initialize(source)
    super
    @busca = BUSCA.new
  end

  def extract
    @comeco = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    @anterior = (@source.metadata || {})[CHAVE].to_h
    return ler_continuacao if continua_de

    super
  end

  private

  # A página colada que é HTML abre o site; o link para um PDF ou planilha, e a página que não é HTML, seguem o Link.
  def ler(result)
    return super if @arquivos && ARQUIVO_DO_LINK.tipo(result.tempfile)
    return super unless HTML_TYPES.include?(result.content_type)

    ler_o_site(result)
  end

  def ler_o_site(result)
    corpo = result.tempfile.read
    base = result.url.presence || target_url
    raiz = ENDERECOS.normalizar(base)
    endereco = ENDERECOS.limpar(base)
    doc = Nokogiri::HTML(corpo, nil, codificacao(corpo, result.charset, html: true))
    # O link relativo se resolve contra o endereço como veio ("/guias/" + "precos" = "/guias/precos"); a raiz já perdeu a
    # barra do fim.
    links = doc.css('a[href]').pluck('href').filter_map { |href| ENDERECOS.limpar(href, base) }
    colada = pagina_de(doc, endereco)
    candidatos = so_a_colada? ? [] : DESCOBERTA.new(@busca, raiz: raiz).candidatos(links)
    montar([colada].compact, candidatos, colada ? [] : [nao_lida(endereco, SEM_TEXTO)])
  end

  # "Ler as que faltaram": um material novo só com as páginas que ficaram de fora do site de origem, sem a colada.
  def ler_continuacao
    origem = @source.agent.sources.da_agente.find_by(id: continua_de, source_type: 'link')
    raiz = origem && ENDERECOS.normalizar(origem.reference)
    return '' if raiz.nil?

    de_fora = Array(origem.metadata.to_h.dig(CHAVE, 'de_fora')).filter_map { |pagina| ENDERECOS.limpar(pagina['url']) }
    do_site = de_fora.select { |endereco| ENDERECOS.site(endereco) == ENDERECOS.site(raiz) }
    montar([], do_site.uniq { |endereco| ENDERECOS.normalizar(endereco) })
  end

  def montar(lidas, candidatos, nao_lidas = [])
    plano = candidatos.first([TETO_DE_PAGINAS - lidas.size, 0].max)
    leitura = { lidas: lidas, caiu: [], de_fora: [], nao_lidas: nao_lidas, motivo: nil, pausa: nil }
    ler_o_plano(plano, leitura)
    alem = candidatos.drop(plano.size)
    leitura[:de_fora].concat(alem)
    leitura[:motivo] ||= 'paginas' if alem.any?
    @source.site = site_lido(leitura, candidatos)
    @source.paginas_de_fora = paginas_de_fora(leitura) if leitura[:de_fora].any?
    texto_e_blocos(leitura[:lidas])
  end

  # "Lendo a página 3 de 20…": o total é o que vai ser lido (a colada mais o plano), nunca o que o site tem.
  def ler_o_plano(plano, leitura)
    antes = leitura[:lidas].size
    plano.each_with_index do |endereco, indice|
      next leitura[:caiu] << endereco if leitura[:pausa] || prazo_acabou?
      next leitura[:de_fora] << endereco if leitura[:motivo] == 'tamanho'
      raise SUPERADA unless @source.leitura_vigente?

      @source.anotar_progresso!(pagina: antes + indice + 1, total: antes + plano.size)
      ler_uma(endereco, leitura)
    end
  end

  def ler_uma(endereco, leitura)
    resposta = @busca.pagina(endereco)
    case resposta.tipo
    # A lida fica com o endereço que respondeu (o https do destino, depois de um salto); as outras, com o do plano.
    when :pagina then guardar(pagina_da_resposta(resposta, resposta.url.presence || endereco), endereco, leitura)
    when :ignorar then leitura[:nao_lidas] << nao_lida(endereco, resposta.motivo)
    when :caiu then leitura[:caiu] << endereco
    when :pausa
      leitura[:caiu] << endereco
      leitura[:pausa] = (resposta.segundos || NOVA_TENTATIVA).to_i.clamp(PAUSA_MINIMA.to_i, PAUSA_MAXIMA.to_i)
    end
  end

  # A página que passaria do teto de caracteres fica de fora, com as seguintes do plano.
  def guardar(pagina, endereco, leitura)
    return leitura[:nao_lidas] << nao_lida(endereco, SEM_TEXTO) if pagina.nil?
    return leitura[:lidas] << pagina if caracteres(leitura[:lidas]) + pagina[:texto].length <= TETO_DE_CARACTERES

    leitura[:de_fora] << endereco
    leitura[:motivo] = 'tamanho'
  end

  def nao_lida(endereco, motivo)
    { 'titulo' => nil, 'url' => endereco, 'motivo' => motivo }
  end

  def pagina_da_resposta(resposta, endereco)
    doc = Nokogiri::HTML(resposta.corpo, nil, codificacao(resposta.corpo, resposta.charset, html: true))
    pagina_de(doc, endereco)
  end

  # { titulo, url, nome, texto, blocos }; nil quando a página não tem texto.
  def pagina_de(doc, endereco)
    titulo = titulo_de(doc)
    doc.css('title').each(&:remove) # o nome da página já abre a seção dela; no texto, seria um trecho só com ele
    arvore = arvore_da_pagina(doc)
    texto = paragraphs(mark_blocks(arvore.dup).text)
    return if texto.blank?

    nome = titulo || ENDERECOS.slug(endereco).presence || ENDERECOS.site(endereco)
    { titulo: titulo, url: endereco, nome: nome, texto: texto, blocos: (blocos_do_site(arvore) if estrutura_ligada?) }
  end

  # O título real (ajuste 4 do Rodrigo, 10/12/2026): o <title>, ou o primeiro h1. Sem nenhum, nil.
  def titulo_de(doc)
    titulo = [doc.at_css('title'), doc.at_css('h1')].filter_map { |no| no&.text.to_s.split.join(' ').presence }.first
    titulo&.first(MAXIMO_DO_TITULO)
  end

  def texto_e_blocos(paginas)
    texto = paginas.map { |pagina| "#{pagina[:nome]}\n\n#{pagina[:texto]}" }.join("\n\n")
    entregar_blocos(referencia: texto) { paginas.flat_map { |pagina| blocos_da_pagina(pagina) } }
    texto
  end

  def blocos_da_pagina(pagina)
    endereco = { endereco: pagina[:url] }
    [bloco_de_titulo(0, pagina[:nome], **endereco), *Array(pagina[:blocos]).map { |bloco| bloco.merge(endereco) }]
  end

  # O que a tela lê (utils/siteLido.js); as chaves vazias ou falsas ficam de fora.
  def site_lido(leitura, candidatos)
    {
      'lidas' => leitura[:lidas].map { |pagina| { 'titulo' => pagina[:titulo], 'url' => pagina[:url] } },
      'de_fora' => sem_titulo(leitura[:de_fora]), 'caiu' => sem_titulo(leitura[:caiu]), 'nao_lidas' => leitura[:nao_lidas],
      'motivo_de_fora' => (leitura[:motivo] if leitura[:de_fora].any?), 'total' => total(leitura), 'teto' => TETO_DE_PAGINAS,
      'so_a_colada' => so_a_colada?, 'continua_de' => continua_de, 'so_achei_esta' => so_achei_esta?(leitura, candidatos)
    }.merge(caiu_de_novo(leitura)).compact_blank
  end

  # A página de fora não foi aberta, e a que não abriu também: não têm título (a tela mostra o endereço).
  def sem_titulo(enderecos)
    enderecos.map { |endereco| { 'titulo' => nil, 'url' => endereco } }
  end

  # As páginas do site, lidas ou não; a que não é página do site (`nao_lidas`) não conta. Só a colada, por escolha da
  # pessoa: o total é o que o site tinha na leitura de antes.
  def total(leitura)
    return [@anterior['total'].to_i, 1].max if so_a_colada?

    leitura[:lidas].size + leitura[:de_fora].size + leitura[:caiu].size
  end

  def so_achei_esta?(leitura, candidatos)
    !so_a_colada? && !continua_de && candidatos.empty? && leitura[:lidas].size == 1
  end

  # A página que não abriu ganha uma nova tentativa sozinha; se esta leitura já é ela, a pessoa decide (desistiu).
  def caiu_de_novo(leitura)
    return {} if leitura[:caiu].empty?
    return { 'desistiu' => true } if @anterior[TENTATIVA_SOZINHA] == true

    { 'nova_tentativa_em' => (leitura[:pausa] || NOVA_TENTATIVA.to_i).seconds.from_now.iso8601 }
  end

  # O cartão do teto (Material::Problemas, o mesmo do PDF): "li 20 de 34" conta as lidas e as de fora; a que não abriu tem
  # o seu próprio aviso na tela do site.
  def paginas_de_fora(leitura)
    { 'texto_alem_do_teto' => leitura[:de_fora].size, 'paginas_total' => leitura[:lidas].size + leitura[:de_fora].size }
  end

  def caracteres(paginas)
    paginas.sum { |pagina| pagina[:texto].length }
  end

  def prazo_acabou?
    Process.clock_gettime(Process::CLOCK_MONOTONIC) - @comeco > PRAZO_DO_SITE
  end

  def so_a_colada?
    @anterior['so_a_colada'] == true
  end

  def continua_de
    @anterior['continua_de']
  end
end
