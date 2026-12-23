# Vender na conversa (#4010): preço e link saem iguais ao texto da dona, conferidos por comparação, sem IA.
#
# - O modelo não copia o preço: recebe o texto dela com uma marca no lugar de cada trecho (`[12.preco.1]`) e escreve a marca. Aqui
#   a marca vira o trecho original.
# - Todo número e todo endereço da fala tem de existir no texto do produto de que ela fala ou numa das fontes (instrução, base usada,
#   conversa). O que é de outro produto não entra, mesmo que já tenha aparecido na conversa.
# - O link que não abre está no texto dela, mas não nos trechos: não vai ao modelo nem ao cliente.
# - Não bateu: `texto` nil e o motivo, e quem chama pede outra versão ao modelo. Nada fora do lugar vai ao cliente.
#
# O que isto não pega: preço por extenso ("noventa e sete reais") e um produto chamado pelo nome do outro. A regra do turno cuida, e
# a prova mede.
class Crm::MetaAds::ComentariosIa::Venda::Trechos
  PEDACOS = Crm::MetaAds::ComentariosIa::Pedacos
  NA_MARCA = { 'price' => 'preco', 'link' => 'link' }.freeze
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
    marcas = marcas_de(care).sort_by { |_marca, trecho| -trecho.length }
    saida = +''
    inicio = 0
    while inicio < texto.length
      lido, no_lugar = na_posicao(texto, inicio, marcas)
      saida << no_lugar
      inicio += lido.length
    end
    saida
  end

  # partes: [{ produto: id do cuidado ou nil, texto: }], na ordem em que a pessoa vai ler. fontes: os textos de onde a atendente pode
  # tirar um número ou um endereço, além do produto.
  def publicar(partes, fontes: [])
    da_conversa = Array(fontes).flat_map { |fonte| conferiveis(fonte) }.to_set
    textos = partes.map do |parte|
      care = @cares.find { |um| um.id == parte[:produto] }
      texto = sem_marcas(parte[:texto].to_s, care)
      motivo = texto.nil? ? MARCA_ERRADA : problema(texto, care, da_conversa)
      return Resultado.new(motivo: motivo) if motivo

      texto.strip
    end
    Resultado.new(texto: textos.reject(&:empty?).join("\n\n").presence)
  end

  private

  # { '12.preco.1' => 'R$ 97' }
  def marcas_de(care)
    care.sells_excerpts.group_by { |trecho| trecho['kind'] }.each_with_object({}) do |(kind, trechos), marcas|
      trechos.each.with_index(1) { |trecho, vez| marcas["#{care.id}.#{NA_MARCA.fetch(kind)}.#{vez}"] = trecho['text'] }
    end
  end

  def esta_aqui?(texto, inicio, trecho)
    texto[inicio, trecho.length] == trecho && PEDACOS.inteiro_em?(texto, inicio, trecho.length)
  end

  # [o que está aqui, o que vai ao modelo no lugar].
  def na_posicao(texto, inicio, marcas)
    site = site_fora_dos_trechos(texto, inicio, marcas)
    return [site, ''] if site

    marca, trecho = marcas.find { |_marca, candidato| esta_aqui?(texto, inicio, candidato) }
    marca ? [trecho, "[#{marca}]"] : [texto[inicio], texto[inicio]]
  end

  # O endereço de site que começa aqui e não é um trecho: não abriu, ou a IA não o leu.
  def site_fora_dos_trechos(texto, inicio, marcas)
    return unless comeca_palavra?(texto, inicio)

    palavra = texto[inicio..].split.first
    return if palavra.include?('@') || marcas.any? { |_marca, trecho| trecho == PEDACOS.limpo(palavra) }

    palavra if site?(palavra)
  end

  def comeca_palavra?(texto, inicio)
    texto[inicio].present? && (inicio.zero? || texto[inicio - 1].blank?)
  end

  # As marcas do produto viram o trecho dela. nil quando sobra marca (de outro produto, inventada ou quebrada) ou colchete, que só
  # a marca usa.
  def sem_marcas(texto, care)
    trocado = (care ? marcas_de(care) : {}).reduce(texto) { |atual, (marca, trecho)| atual.gsub("[#{marca}]") { trecho } }
    trocado unless trocado.include?('[') || PEDACOS.de(trocado).any? { |pedaco| marca?(pedaco) }
  end

  def marca?(pedaco)
    partes = pedaco.split('.')
    partes.size == 3 && NA_MARCA.value?(partes.second) && [partes.first, partes.last].all? { |parte| so_digitos?(parte) }
  end

  def problema(texto, care, da_conversa)
    do_produto = care ? conferiveis(marcado(care)) + dos_trechos(care) : []
    ditos = conferiveis(texto) - do_produto
    return OUTRO_PRODUTO if ditos.intersect?((@cares - [care]).flat_map { |outro| dos_trechos(outro) })

    SEM_FONTE unless ditos.all? { |dito| da_conversa.include?(dito) }
  end

  def dos_trechos(care)
    care.sells_excerpts.flat_map { |trecho| conferiveis(trecho['text']) }
  end

  # O que se confere: o número sem o que vem colado ("R$97" e "97%" são 97) e o endereço inteiro.
  def conferiveis(texto)
    PEDACOS.de(texto).filter_map do |pedaco|
      endereco?(pedaco) ? pedaco : numero(pedaco)
    end
  end

  def numero(pedaco)
    letras = pedaco.chars
    primeiro = letras.index { |letra| PEDACOS.digito?(letra) }
    primeiro && letras[primeiro..(letras.rindex { |letra| PEDACOS.digito?(letra) })].join
  end

  # Site, e-mail ou perfil: "casalume.example/mentoria", "https://…", "oi@casalume.example", "@casalume".
  def endereco?(pedaco)
    pedaco.include?('@') || site?(pedaco)
  end

  def site?(pedaco)
    pedaco.include?('://') || PEDACOS.limpo(pedaco).tr('/?#:', ' ').split.any? { |parte| nome_de_site?(parte) }
  end

  # "casalume.example": nomes separados por ponto, e o último só de letras.
  def nome_de_site?(parte)
    nomes = parte.split('.')
    return false if nomes.size < 2 || nomes.any?(&:empty?)

    nomes.last.length > 1 && nomes.last.each_char.all? { |letra| PEDACOS.letra?(letra) }
  end

  def so_digitos?(texto)
    texto.present? && texto.each_char.all? { |letra| PEDACOS.digito?(letra) }
  end
end
