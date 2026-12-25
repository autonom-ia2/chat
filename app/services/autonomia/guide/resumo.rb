# O encolhimento da resposta da plataforma, para ela caber onde vai ser lida
# (extraído da `Consulta` na issue #568).
#
# Mora separado porque são duas responsabilidades diferentes: a `Consulta`
# decide O QUE ler e faz a chamada com a permissão de quem perguntou; aqui se
# decide QUANTO disso cabe. Juntas, passavam de 175 linhas de código e qualquer
# mexida numa mexia na outra.
#
# O critério é sempre o mesmo, e é o do Rodrigo: **resposta certa e completa**.
# Cortar é o último recurso, e cortar calado é proibido — quem lê precisa saber
# que o que chegou é um pedaço, senão conta a amostra como se fosse o total.
class Autonomia::Guide::Resumo
  include ::Autonomia::Guide::SemSegredos

  # Tetos medidos, não escolhidos no chute.
  #
  # São TETO, não custo fixo: uma conta com três caixas gasta ~1.700
  # caracteres. Só paga o tamanho quem tem o tamanho.
  MAX_ITENS = 500

  # 100.000, por decisão do Rodrigo em 21/09/2026. O critério que ele fixou não
  # é custo — a chave de IA é do cliente — e sim resposta certa e completa.
  # Quem lê por FERRAMENTA passa um teto bem menor (`GuiaLeitura::TETO`), porque
  # a saída de uma ferramenta tem limite próprio.
  MAX_TEXTO = 100_000

  # Dois mil, a pedido do Rodrigo em 21/09/2026, pelo mesmo critério: resposta
  # completa vale mais do que lista enxuta. Com 400, a listagem entregava nome e
  # status e jogava fora o que o cliente escreveu — quem perguntasse "o que
  # estão reclamando" recebia uma lista muda.
  MAX_TEXTO_DE_CAMPO = 2_000

  # Teto por item, para um recurso gordo não comer a lista inteira. Cinco mil,
  # por decisão do Rodrigo em 21/09/2026: oitocentos foi medido curto demais (um
  # card do CRM real dá 816 e perdia o nome do cliente, do funil e da caixa de
  # uma vez); cinco mil deixa o item vir praticamente inteiro.
  MAX_TEXTO_DE_ITEM = 5_000

  # Espaço reservado para a nota de contagem, que é escrita DEPOIS de saber
  # quantos itens couberam — e por isso não dá para medir antes. É o teto do
  # texto dela, com folga para os números.
  MARGEM_DA_NOTA = 250

  # `filtros`: os parâmetros da leitura, para o total ser o do recorte pedido (`TotalDaLeitura`).
  # `trecho` (#4082, 1.7): `item`, o id de um item da lista, e `parte`, qual pedaço do texto comprido (`TextosLongos`).
  def initialize(corpo:, campos: nil, teto: MAX_TEXTO, filtros: {}, trecho: {})
    @corpo = corpo
    @item = trecho[:item].presence&.to_s
    # Só a ferramenta de leitura manda `trecho`: só para ela faz sentido dizer como ler o resto.
    @da_para_reler = trecho.key?(:parte)
    @parte = [trecho[:parte].to_i, 1].max
    @longos = ::Autonomia::Guide::TextosLongos.new(parte: trecho[:parte], reler: @da_para_reler)
    @campos = campos
    @teto = teto
    @filtros = filtros
  end

  attr_reader :teto

  def texto
    @texto ||= resumir(@corpo, @campos, @teto)
  end

  # Algum item da lista ficou de fora por falta de espaço. Vale depois de `texto`.
  def cortou? = @cortou == true

  # A lista de uma resposta da API, no nível em que ela mora, sem cópia; nil quando não é lista.
  def self.lista_em(dados)
    lista = new(corpo: nil).send(:lista_de, dados)
    lista if lista.is_a?(Array)
  end

  # A lista inteira e o total que a plataforma informou, sem corte e sem segredo (#936): a tarefa
  # longa precisa do id e dos campos de cada item, não de um texto para o modelo ler.
  def self.lista_e_total(dados, filtros: {})
    resumo = new(corpo: nil)
    lista = resumo.send(:lista_de, dados)
    lista = nil unless lista.is_a?(Array)
    [lista && resumo.send(:sem_segredos, lista), ::Autonomia::Guide::TotalDaLeitura.new(dados, filtros: filtros, vieram: lista&.size).valor]
  end

  private

  # Resposta de API é verbosa e cheia de campo que não ajuda a responder. Corta
  # para caber no contexto sem virar ruído — e sem inventar: o que sobra é o que
  # a API devolveu.
  def resumir(corpo, campos, teto)
    dados = JSON.parse(corpo.to_s)
    lista = lista_de(dados)
    return item_unico(lista, campos, teto) unless lista.is_a?(Array)
    # Lista de valores simples (as etiquetas de uma conversa: ["sinistro"]) não tem campo para resumir:
    # vai como veio. Antes, achatar um texto levantava NoMethodError DEPOIS de a ação já ter valido, e o
    # Guia dizia à pessoa que nada tinha mudado.
    return valores_simples(lista, teto) unless lista.all?(Hash)
    return um_da_lista(lista, campos, teto) if @item

    # Sem `item`, a `parte` é da lista, e o texto comprido de cada um mostra a primeira.
    @longos = ::Autonomia::Guide::TextosLongos.new(reler: @da_para_reler)
    resumir_objetos(dados, lista, campos, teto)
  rescue JSON::ParserError
    @longos.puro(corpo, teto)
  end

  def valores_simples(lista, teto)
    texto = JSON.generate(lista)
    return texto if texto.length <= teto

    partes = em_partes_da_lista(lista, teto - MARGEM_DA_NOTA)
    return "#{JSON.generate(partes.itens)} [NOTA INTERNA, não repita: são #{lista.size} nesta leitura.#{partes.nota}]" if partes

    mostrados = cabem(lista, teto - MARGEM_DA_NOTA)
    "#{JSON.generate(mostrados)} [NOTA INTERNA, não repita: são #{lista.size} nesta leitura, e só #{mostrados.size} couberam. " \
      'Diga que está mostrando uma parte.]'
  end

  # Um item só, escolhido pelo id: é como se lê até o fim o texto comprido de um deles.
  def um_da_lista(lista, campos, teto)
    item = lista.find { |um| um['id'].to_s == @item }
    return em_partes(sem_segredos(item), campos, teto) if item

    "O item #{@item} não está nesta página da leitura. Confira o id ou leia a página em que ele está, com os mesmos filtros."
  end

  def resumir_objetos(dados, lista, campos, teto)
    limpos = lista.map { |item| sem_segredos(item) }
    catalogo = campos.present? ? nil : catalogo_de_campos(limpos.first)
    # O orçamento é do TEXTO INTEIRO, e as notas fazem parte dele. Sem descontar
    # as duas, a resposta estoura o teto de saída da ferramenta e o `Bound`
    # corta o fim — justamente onde mora o total.
    catalogo ||= campos_inexistentes(limpos, campos)
    itens = escolhidos(limpos, campos)
    notas = "#{@longos.nota}#{catalogo}"
    total = ::Autonomia::Guide::TotalDaLeitura.new(dados, filtros: @filtros, vieram: lista.size)
    "#{mostrados_e_total(itens, total, teto - notas.length - MARGEM_DA_NOTA)}#{notas}"
  end

  def mostrados_e_total(itens, total, teto)
    partes = em_partes_da_lista(itens, teto)
    mostrados = partes ? partes.itens : cabem(itens, teto)
    @cortou = mostrados.size < itens.size

    "#{JSON.generate(mostrados)}#{@cortou && partes ? total.nota_da_parte(partes.nota) : total.nota(mostrados.size)}"
  end

  # Só na leitura que dá para repetir: ali o que não coube se pede pela `parte`.
  def em_partes_da_lista(itens, teto)
    ::Autonomia::Guide::PartesDaLista.new(itens, teto: teto, parte: @parte) if @da_para_reler
  end

  # Com `campos`, o que foi pedido; sem, o que identifica o item.
  def escolhidos(limpos, campos)
    limpos.map { |item| campos.present? ? pedidos(item, campos) : enxuto(item) }
  end

  # Os campos que quem chamou pediu, e só eles. Sem filtro por forma: quem pede
  # `last_non_activity_message.content` quer o texto da mensagem, e cortá-lo por
  # ser longo seria desobedecer em silêncio. O que passa do tamanho de uma parte
  # mostra o começo, marcado (`TextosLongos`). O teto por item continua valendo —
  # um campo sozinho não pode comer a lista —, e o campo que não coube é dito.
  def pedidos(item, campos)
    inteiro = achatado(item).slice(*Array(campos).map(&:to_s)).transform_values { |valor| @longos.pedaco(valor) }
    cabe = cabe_no_item(inteiro)
    fora = inteiro.keys - cabe.keys
    fora.empty? ? cabe : cabe.merge('nao_couberam' => fora)
  end

  # Campo pedido que o recurso não tem não pode sumir calado (#593). Medido em
  # 22/09/2026: pedindo `id` e `name` às caixas de um funil — que têm
  # `inbox.name`, não `name` —, cada item voltou só com `{"id":7}`, o id da
  # LIGAÇÃO. A caixa WhatsApp Comercial também tinha id 7, e o Guia afirmou a
  # um cliente que ela estava no funil errado.
  def campos_inexistentes(limpos, campos)
    return nil if limpos.empty?

    existentes = limpos.flat_map { |item| achatado(item).keys }.uniq
    ausentes = Array(campos).map(&:to_s) - existentes
    return nil if ausentes.empty?

    " [NOTA INTERNA, não repita: estes campos NÃO existem neste recurso e não vieram: #{ausentes.join(', ')}. " \
      "Os que existem são: #{existentes.join(', ')}. Não tire conclusão do que faltou: leia de novo com os nomes certos.]"
  end

  # O que mais existe neste recurso, para quem chamou poder pedir na próxima.
  # É isto que substitui a adivinhação: em vez de eu escolher os campos certos
  # para 270 recursos, cada um diz o que tem e quem leu a pergunta escolhe.
  def catalogo_de_campos(item)
    return nil if item.blank?

    nomes = achatado(item).keys
    return nil if nomes.blank?

    ' [NOTA INTERNA, não repita: cada item acima veio resumido. Os campos ' \
      "disponíveis neste recurso são: #{nomes.join(', ')}. Precisando de algum que não veio, " \
      'leia de novo passando `campos` — aí cabem mais itens na mesma resposta.]'
  end

  # O que não é lista é o detalhe de um item: vai inteiro, menos os segredos.
  # O que não cabe numa leitura vem em partes, ou só com os `campos` pedidos. Onde não dá para reler (a resposta de uma
  # ação), o corte é por caractere e por isso PRECISA avisar — calado, ele
  # entrega ao modelo um JSON partido no meio que parece completo.
  def item_unico(dados, campos, teto)
    limpos = sem_segredos(dados)
    texto = JSON.generate(limpos)
    return texto if texto.length <= teto

    return em_partes(limpos, campos, teto) if @da_para_reler && limpos.is_a?(Hash)

    "#{texto[0, teto]} (esta resposta foi cortada no meio; NÃO afirme totais nem trate a lista " \
      'acima como completa.)'
  end

  # O registro que não cabe numa leitura, inteiro, uma parte de cada vez (`EmPartes`).
  def em_partes(registro, campos, teto)
    pedido = achatado(registro).slice(*campos.map(&:to_s)).presence if campos.present?
    ausentes = campos_inexistentes([registro], campos) if campos.present?
    partes = ::Autonomia::Guide::EmPartes.new(pedido || registro, teto: teto - ausentes.to_s.length)
    "#{partes.texto(@parte)}#{ausentes}"
  end

  # A API embrulha a lista de jeitos diferentes conforme o recurso, e às vezes em
  # mais de um nível: conversas vêm como `data: { meta:, payload: [...] }`.
  # Desembrulhar um nível só fazia conversas e notificações caírem no caminho do
  # item único — sem enxugar, sem corte por item e sem aviso. A partir de umas
  # doze conversas o modelo recebia um JSON partido achando que estava inteiro.
  def lista_de(dados)
    return dados unless dados.is_a?(Hash)

    interno = dados['payload'] || dados['data']
    return dados if interno.nil?
    return interno.values.first if uma_lista_embrulhada?(interno)

    lista_de(interno)
  end

  def uma_lista_embrulhada?(interno)
    interno.is_a?(Hash) && interno.size == 1 && interno.values.first.is_a?(Array)
  end

  # Numa LISTA o que importa é distinguir um item do outro; o detalhe de um item
  # se pede pelo item — e isso funciona, porque as rotas com `:id` estão no
  # catálogo. Sem isto, uma caixa de entrada ia inteira com seus 43 campos
  # (~3.000 bytes medidos em produção) e três caixas já estouravam o orçamento:
  # o Guia respondia "apareceu uma caixa" para quem tem três.
  #
  # O corte é por FORMA, não por nome de campo: fora nulo, vazio, aninhado e
  # texto longo. Uma lista de campos por recurso apodreceria a cada campo novo
  # da plataforma, e teria que ser escrita 270 vezes. Assim, uma caixa cai para
  # ~645 bytes mantendo nome, tipo de canal, telefone, fuso e as chaves de
  # configuração — e cabem 20 caixas onde cabia uma.
  #
  # Leitura de UM item não passa por aqui: lá o detalhe é o ponto.
  def enxuto(item)
    return item unless item.is_a?(Hash)

    simples = achatado(item, so_identidade: true).select { |_campo, valor| identifica?(valor) }
    cabe_no_item(simples.transform_values { |valor| comprido?(valor) ? @longos.comeco(valor) : valor })
  end

  def cabe_no_item(item)
    return item if JSON.generate(item).length <= MAX_TEXTO_DE_ITEM

    sobrando = item.dup
    # Quem sai primeiro é o que veio de DENTRO de um objeto aninhado, não o
    # campo mais longo. Só por tamanho, o nome de um contato — "Maria Aparecida
    # dos Santos Albuquerque de Oliveira Nascimento Filha" — saía antes de vinte
    # e cinco atributos curtos e irrelevantes. Medido: o nome sumia da lista.
    #
    # O campo de topo é a identidade do registro; o achatado é contexto que veio
    # junto. Dentro de cada grupo, o mais longo sai primeiro, e o nome do campo
    # desempata: `sort_by` no MRI não é estável, e sem desempate a mesma conta
    # responderia diferente em duas leituras.
    ordem = item.keys.sort_by do |campo|
      [campo.to_s.include?(CAMINHO_ACHATADO) ? 0 : 1, -"#{campo}#{item[campo]}".length, campo.to_s]
    end
    # `ordem` é um Array de CHAVES, não um Hash. O `rubocop -A` já reescreveu
    # este laço para `each_key` uma vez, método que Array não tem: o crash
    # derrubou a leitura de conversas inteira e ficou escondido atrás de um
    # rescue genérico. Não deixe a autocorreção mexer aqui de novo.
    ordem.each do |campo|
      break if JSON.generate(sobrando).length <= MAX_TEXTO_DE_ITEM

      sobrando.delete(campo)
    end
    sobrando
  end

  # Nome de gente costuma morar aninhado. Numa conversa, quem é o cliente está
  # em `meta.sender.name`, e o corte por forma jogava o `meta` inteiro fora: a
  # lista de conversas chegava sem nome nenhum, só id e status — inútil para
  # "quais conversas eu tenho".
  #
  # Então os valores simples que estão a até dois níveis sobem para o topo, com
  # o caminho no nome (`meta.sender.name`). Continua sendo corte por forma: não
  # há lista de campos por recurso, e o que não é valor simples segue de fora.
  # O ponto marca de onde o valor veio: `meta.sender.name` nasceu aninhado.
  CAMINHO_ACHATADO = %(.).freeze
  NIVEIS_ACHATADOS = 2

  # O que se aproveita de um REGISTRO que veio embutido dentro de outro. Não é
  # uma lista de campos por recurso — é o que "identidade" quer dizer em
  # qualquer um dos 270: como esse registro se chama e como apontar para ele.
  IDENTIDADE = %w[id name title label email phone_number subject].freeze

  # Um objeto aninhado é uma de duas coisas, e a diferença entre elas custou a
  # resposta errada de 21/09/2026:
  #
  # - **invólucro** — `meta`, `additional_attributes`, `provider_config`. Não é
  #   registro de nada, só agrupa campos do próprio item. Os campos dele passam.
  # - **registro** — `meta.sender` (o cliente), `last_non_activity_message` (a
  #   última mensagem). Tem vida própria, e por isso tem `id`. Dele se aproveita
  #   só a identidade.
  #
  # Sem essa distinção, uma conversa vinha com a última mensagem INTEIRA colada
  # dentro — com o remetente dela, a conversa dela e o texto duplicado em dois
  # campos. Medido em produção: 2.700 caracteres por conversa, 61% deles vindos
  # desse único registro embutido. Vinte e cinco conversas viravam 67 mil
  # caracteres, e o modelo se perdia neles com o dado certo na mão.
  #
  # Quem quiser o que ficou de fora pede por `campos` — e aí vem sem filtro.
  def achatado(item, nivel = 0, so_identidade: false)
    item.each_with_object({}) do |(campo, valor), plano|
      if valor.is_a?(Hash) && nivel < NIVEIS_ACHATADOS
        interno = so_identidade ? so_o_que_identifica(valor) : valor
        achatado(interno, nivel + 1, so_identidade: so_identidade).each do |chave, v|
          plano["#{campo}#{CAMINHO_ACHATADO}#{chave}"] = v
        end
      else
        plano[campo.to_s] = valor
      end
    end
  end

  def so_o_que_identifica(objeto)
    registro?(objeto) ? objeto.slice(*IDENTIDADE) : objeto
  end

  # Tem `id` próprio = é um registro, não um invólucro. É o mesmo critério por
  # FORMA do resto do arquivo: nada de nome de campo por recurso.
  def registro?(objeto)
    objeto.key?('id')
  end

  def identifica?(valor)
    return false if valor.blank? && valor != false

    !(valor.is_a?(Hash) || valor.is_a?(Array))
  end

  # Passou disto, na lista vai só o começo (`TextosLongos`), marcado: antes o campo sumia sem aviso, e o e-mail comprido
  # parecia vazio.
  def comprido?(valor) = valor.is_a?(String) && valor.length > MAX_TEXTO_DE_CAMPO

  # Corta por ITEM, nunca por caractere. Cortar o texto no meio de um objeto
  # entregava ao modelo uma lista que PARECIA inteira e era um pedaço: com oito
  # caixas de entrada volumosas, o JSON era truncado na quinta e o Guia
  # respondia "você tem 5 caixas" para quem tem 8, com toda a confiança.
  def cabem(lista, teto)
    orcamento = teto
    lista.first(MAX_ITENS).take_while do |item|
      orcamento -= JSON.generate(item).length + 1
      orcamento.positive?
    end
  end
end
