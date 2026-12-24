# Vender na conversa (#4010): preço e link saem iguais ao texto da dona, conferidos por comparação, sem IA.
#
# - O modelo não copia o preço: recebe o texto dela com uma marca no lugar de cada trecho (`[12.preco.1]`) e escreve a marca. Aqui
#   a marca vira o trecho original. O link que não abre sai do texto antes de ir ao modelo.
# - Todo número e todo endereço da fala tem de existir no texto do produto de que ela fala, numa das fontes (instrução, base usada) ou
#   na conversa. O que é de outro produto não entra, mesmo que já tenha aparecido na conversa.
# - Valor (dinheiro, porcentagem, parcela) só vale contra outro valor igual: "3 aulas" não autoriza "R$ 3".
# - A conversa não autoriza valor nem site: o preço e o link de ontem podem ter mudado, e "faz por R$ 50?" é proposta da pessoa.
# - Não bateu: `texto` nil e o motivo, e quem chama pede outra versão ao modelo. Nada fora do lugar vai ao cliente.
#
# O que isto não pega: preço por extenso ("noventa e sete reais"), valor sem moeda e um produto chamado pelo nome do outro. A regra do
# turno cuida, e a prova mede.
class Crm::MetaAds::ComentariosIa::Venda::Trechos
  PEDACOS = Crm::MetaAds::ComentariosIa::Pedacos
  DITOS = Crm::MetaAds::ComentariosIa::Venda::Ditos
  FONTES = Crm::MetaAds::ComentariosIa::Venda::Fontes
  NA_MARCA = { 'price' => 'preco', 'link' => 'link' }.freeze
  PRECO = 'price'.freeze
  QUEBRADO = 'broken_link'.freeze
  MARCA_ERRADA = 'marca'.freeze
  OUTRO_PRODUTO = 'outro_produto'.freeze
  SEM_FONTE = 'sem_fonte'.freeze

  Resultado = Struct.new(:texto, :motivo, keyword_init: true)

  # cares: os cuidados cujos blocos foram ao modelo.
  def initialize(cares)
    @cares = Array(cares)
  end

  # O texto da dona para o modelo, com as marcas no lugar do preço e do link.
  def marcado(care)
    texto = care.sells_text.to_s
    trocas = trocas_de(care)
    saida = +''
    inicio = 0
    while inicio < texto.length
      trecho, no_lugar = trocas.find { |kind, candidato, _| esta_aqui?(texto, inicio, kind, candidato) }&.drop(1)
      saida << (no_lugar || texto[inicio])
      inicio += trecho ? trecho.length : 1
    end
    saida
  end

  # partes: [{ produto: id do cuidado ou nil, texto: }], na ordem em que a pessoa vai ler. fontes: os textos da empresa que valem hoje,
  # além do produto. lidos: o que já veio lido (Fontes). conversa: o que a pessoa e a empresa já disseram.
  def publicar(partes, fontes: [], lidos: [], conversa: [])
    permitidos = DITOS.autorizam(permitidos(fontes, conversa) + lidos - quebrados)
    textos = partes.map do |parte|
      texto, motivo = conferir(parte, permitidos)
      return Resultado.new(motivo: motivo) if motivo

      texto.strip
    end
    Resultado.new(texto: textos.reject(&:empty?).join("\n\n").presence)
  end

  private

  def permitidos(fontes, conversa)
    da_conversa = Array(conversa).flat_map { |fala| DITOS.de(fala) }.reject { |dito| dito.valor? || dito.site? }
    Array(fontes).flat_map { |fonte| FONTES.do_texto(fonte) } + da_conversa
  end

  def quebrados
    @cares.flat_map { |care| care.sells_excerpts.select { |trecho| trecho['kind'] == QUEBRADO } }
          .flat_map { |trecho| DITOS.de(trecho['text']) }
  end

  # [texto, nil] ou [nil, motivo].
  def conferir(parte, permitidos)
    care = @cares.find { |um| um.id == parte[:produto] }
    texto = sem_marcas(parte[:texto].to_s, care)
    motivo = texto.nil? ? MARCA_ERRADA : problema(texto, care, permitidos)
    motivo ? [nil, motivo] : [texto, nil]
  end

  # { '12.preco.1' => 'R$ 97' }
  def marcas_de(care)
    care.sells_excerpts.group_by { |trecho| trecho['kind'] }.slice(*NA_MARCA.keys).each_with_object({}) do |(kind, trechos), marcas|
      trechos.each.with_index(1) { |trecho, vez| marcas["#{care.id}.#{NA_MARCA[kind]}.#{vez}"] = trecho['text'] }
    end
  end

  # [tipo, trecho, o que vai no lugar], do maior para o menor.
  def trocas_de(care)
    marcas = marcas_de(care).invert
    care.sells_excerpts.map { |trecho| [trecho['kind'], trecho['text'], trecho['kind'] == QUEBRADO ? '' : "[#{marcas[trecho['text']]}]"] }
        .sort_by { |_kind, trecho, _| -trecho.length }
  end

  def esta_aqui?(texto, inicio, kind, trecho)
    return false unless texto[inicio, trecho.length] == trecho
    return PEDACOS.inteiro_em?(texto, inicio, trecho.length) if kind == PRECO

    PEDACOS.endereco_inteiro_em?(texto, inicio, trecho.length)
  end

  # As marcas do produto viram o trecho dela. nil quando sobra marca (de outro produto, inventada ou quebrada) ou colchete, que só
  # a marca usa.
  def sem_marcas(texto, care)
    trocado = (care ? marcas_de(care) : {}).reduce(texto) { |atual, (marca, trecho)| atual.gsub("[#{marca}]") { trecho } }
    trocado unless trocado.include?('[') || PEDACOS.de(trocado).any? { |pedaco| marca?(pedaco) }
  end

  def marca?(pedaco)
    partes = pedaco.split('.')
    partes.size == 3 && NA_MARCA.value?(partes.second) && [partes.first, partes.last].all? { |parte| PEDACOS.so_digitos?(parte) }
  end

  def problema(texto, care, permitidos)
    do_produto = care ? FONTES.do_texto(care.sells_text) + dos_trechos(care) - quebrados : []
    restam = DITOS.de(texto) - DITOS.autorizam(do_produto)
    return OUTRO_PRODUTO if restam.intersect?((@cares - [care]).flat_map { |outro| so_dele(outro) })

    SEM_FONTE if (restam - permitidos).any?
  end

  # O que só pode sair na parte dele: os trechos e, se a IA não os leu, os valores do texto.
  def so_dele(care)
    dos_trechos(care) + com_numero(DITOS.de(care.sells_text).select(&:valor?))
  end

  # A dona pode ter escrito o preço sem a moeda: "Mentoria 497" autoriza "R$ 497".
  def dos_trechos(care)
    care.sells_excerpts.reject { |trecho| trecho['kind'] == QUEBRADO }.flat_map do |trecho|
      lidos = fonte_de(trecho['text'])
      trecho['kind'] == PRECO && lidos.none?(&:valor?) ? lidos + DITOS.dinheiro_sem_moeda(trecho['text']) : lidos
    end
  end

  def fonte_de(texto)
    com_numero(DITOS.de(texto))
  end

  # Quem pode dizer "R$ 97" pode dizer "97".
  def com_numero(lidos)
    lidos + lidos.select(&:valor?).map(&:sem_moeda)
  end
end
