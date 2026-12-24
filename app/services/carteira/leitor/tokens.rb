# Os pedaços do texto de uma página, para comparar valor com valor (E6, #2899). A conferência do leitor nunca procura um
# valor "em algum lugar do texto": "001234" dentro de "EX-001234", "Ana" dentro de "Banana" e "2254" dentro de
# "2.254,98" não são o valor escrito. Aqui o texto vira pedaços inteiros, e só pedaço inteiro se compara.
#
# - `palavras`: letras e dígitos seguidos, sem acento e em minúsculas; todo o resto separa. Serve ao texto corrido
#   (nome, seguradora, bem).
# - `blocos`: o que está escrito junto, com a pontuação de dentro ("ex-001234", "1.234,56", "12/11/2026",
#   "nome@exemplo.com", "r$", "7,38%"). Espaço, quebra de linha e a pontuação de fora (dois-pontos, parênteses)
#   separam; a pontuação das pontas sai (o ponto do fim da frase). O cifrão e o sinal de porcentagem ficam no bloco:
#   são eles que dizem se "1.234,56" é dinheiro. Deles saem `numeros` (os dígitos do bloco que só tem número),
#   `centavos` (os valores em dinheiro) e `centavos_com_cifrao` (só os que vêm logo depois de "R$").
#
# Não interpreta nada: separa por caractere, com método de texto, sem regex. Quem entende o texto é o modelo.
class Carteira::Leitor::Tokens
  include Carteira::Leitor::Reservado

  # Os espaços que não quebram linha: sem o acento virariam "?", grudados no que vem depois.
  ESPACOS_DO_PDF = "\u00A0\u2007\u2009\u202F".freeze
  FORA_DA_PALAVRA = '^a-z0-9'.freeze
  FORA_DO_BLOCO = '^a-z0-9.,/@_+$%-'.freeze
  PONTAS = '.,/@_+-'.freeze
  SO_DIGITOS = '^0-9'.freeze
  DE_NUMERO = '0-9./-'.freeze
  DE_DINHEIRO = '0-9.,'.freeze
  PONTO = '.'.freeze
  VIRGULA = ','.freeze
  CIFRAO = 'r$'.freeze
  PORCENTO = '%'.freeze
  SEPARADORES = %w[. - /].freeze
  CASAS_DOS_CENTAVOS = 2
  CENTAVOS_POR_REAL = 100
  # Os pedaços do CPF e do CNPJ: o texto do PDF pode vir com espaço em qualquer um dos cortes ("529 982 247 25", "529 98224725",
  # "11 222 333 0001 81").
  PEDACOS_DE_DOCUMENTO = [[3, 3, 3, 2], [2, 3, 3, 4, 2]].freeze
  # O que os PDFs põem no lugar dos dígitos escondidos ("***.456.789-**", "XXX.456.789-XX"); o ponto preto vira "?" sem o acento.
  ESCONDE = '*x?#'.freeze
  ESCONDIDO = '#'.freeze
  FORA_DO_ESCONDIDO = "^0-9# \t\r\n./-".freeze
  FIM_DO_NUMERO = '|'.freeze
  # Com menos dígitos à vista que isto é o modelo de um formulário, e não o documento de alguém.
  MINIMO_A_VISTA = 2
  # E com menos que isto não dá para dizer de quem é: dois CPF terminados em 25 ficam iguais em "***.***.***-25".
  A_VISTA_QUE_IDENTIFICA = 5
  # O número da filial no CNPJ não conta: quase toda empresa é "0001".
  TAMANHO_DO_CPF = 11
  TAMANHO_DO_CNPJ = 14
  FILIAL = (8..11)
  # "0800xxx0004", tudo junto, tem o tamanho de um CPF. Só com o meio escondido: "080012345**" pode ser um CPF.
  TELEFONES_DE_SERVICO = %w[0300### 0500### 0800### 0900###].freeze
  # 12/11/2026, 12/11/26 ou 2026-11-12.
  TAMANHOS_DA_DATA = [[2, 2, 4], [2, 2, 2], [4, 2, 2]].freeze

  def self.digitos(texto)
    texto.to_s.delete(SO_DIGITOS)
  end

  # O trecho aparece inteiro e seguido dentro da lista? Lista vazia nunca aparece.
  def self.sequencia?(lista, trecho)
    return false if trecho.empty?

    (0..lista.size - trecho.size).any? { |inicio| lista[inicio] == trecho.first && lista[inicio, trecho.size] == trecho }
  end

  # O documento escondido é este? Só com dígitos à vista que bastem para dizer.
  def self.o_mesmo?(escondido, documento)
    quem_e = escondido.length == TAMANHO_DO_CNPJ ? escondido.dup.tap { |numero| numero.slice!(FILIAL) } : escondido
    escondido.length == documento.length && quem_e.delete(ESCONDIDO).length >= A_VISTA_QUE_IDENTIFICA &&
      escondido.chars.zip(documento.chars).all? { |um, outro| [ESCONDIDO, outro].include?(um) }
  end

  # O bloco tem a forma de uma data?
  def self.data?(bloco)
    SEPARADORES.any? { |separador| TAMANHOS_DA_DATA.include?(bloco.split(separador).map(&:length)) }
  end

  def initialize(texto)
    @texto = ActiveSupport::Inflector.transliterate(texto.to_s.tr(ESPACOS_DO_PDF, ' '), locale: :en).downcase
  end

  def palavras
    @palavras ||= @texto.tr(FORA_DA_PALAVRA, ' ').split
  end

  def blocos
    @blocos ||= em_blocos(@texto)
  end

  # O fim de cada linha emendado no começo da linha seguinte: o e-mail que a quebra de linha partiu em dois volta a ser
  # um bloco. Só a quebra de linha é emendada, nunca o espaço.
  def blocos_emendados
    @blocos_emendados ||= pares_de_linhas.flat_map { |de_cima, de_baixo| em_blocos(de_cima.last + de_baixo.first) }
  end

  # Como `blocos_emendados`, mas só onde a quebra caiu num separador: a linha de cima termina, ou a de baixo começa, com
  # ponto, traço ou barra ("EX-2026." e "001234"). É a emenda do número da apólice: dois números que só estão um
  # embaixo do outro ("12345" e "6789") não viram um número só.
  def blocos_emendados_no_separador
    @blocos_emendados_no_separador ||= pares_de_linhas.flat_map do |de_cima, de_baixo|
      SEPARADORES.include?(de_cima.last[-1]) || SEPARADORES.include?(de_baixo.first[0]) ? em_blocos(de_cima.last + de_baixo.first) : []
    end
  end

  # Para cada bloco, os dígitos dele quando só tem número ("123.456.789-00", "99999-0001", "12/11/2026"); nil no bloco
  # que tem letra ou vírgula. Na mesma ordem dos blocos, para saber o que está escrito em seguida do quê.
  def numeros
    @numeros ||= blocos.map { |bloco| bloco.delete(SO_DIGITOS) if bloco.delete(DE_NUMERO).empty? }
  end

  # Os dígitos dos blocos de número seguidos que, juntos, têm os pedaços de um CPF ou de um CNPJ.
  def documentos_em_pedacos
    documentos_nos(pedacos_dos_blocos, desde: 2)
  end

  # Os CPF e CNPJ com parte dos dígitos escondida, com "#" no lugar de cada um deles.
  def documentos_escondidos
    trechos = @texto.tr(ESCONDE, ESCONDIDO).tr(FORA_DO_ESCONDIDO, FIM_DO_NUMERO).split(FIM_DO_NUMERO)
    trechos.select { |trecho| trecho.include?(ESCONDIDO) }.flat_map { |trecho| escondidos_no(trecho) }
  end

  # As datas (como estão escritas) e os valores em dinheiro (em centavos) da página, na ordem em que aparecem.
  def datas_e_valores
    @datas_e_valores ||= blocos.each_with_index.filter_map { |bloco, indice| self.class.data?(bloco) ? bloco : dinheiro_em(indice)&.first }
  end

  # Os dígitos estão escritos em blocos de número seguidos, sem nada no meio? "(11) 99999-0001" são dois blocos.
  def numeros_seguidos?(digitos)
    digitos.present? && numeros.each_index.any? { |inicio| seguidos_desde?(inicio, digitos) }
  end

  # Os valores em dinheiro escritos, em centavos: o bloco só de dígitos, ponto e vírgula, com dois dígitos depois da
  # vírgula ("1.234,56" é 123456). Valor escrito sem os centavos não entra, e o que está encostado em "%" ("7,38%",
  # "7,38 %") é porcentagem, nunca dinheiro. Sem "R$" antes, o bloco pode ser outra medida ("1.250,50 kg"): entra
  # aqui, mas não em `centavos_com_cifrao`.
  def centavos
    @centavos ||= dinheiro.map(&:first)
  end

  # Só os valores que vêm logo depois de "R$", com ou sem espaço ("R$ 1.234,56", "R$1.234,56").
  def centavos_com_cifrao
    @centavos_com_cifrao ||= dinheiro.select(&:last).map(&:first)
  end

  # O texto é dado de cliente: não aparece em log nem em mensagem de erro.
  def inspect
    "#<#{self.class.name} blocos=#{blocos.size}>"
  end

  private

  def escondidos_no(trecho)
    blocos = trecho.split.map { |bloco| telefone?(bloco) ? [''] : bloco.tr('/-', '..').split('.').reject(&:empty?) }
    documentos_nos(blocos, desde: 1).select { |documento| (MINIMO_A_VISTA...documento.length).cover?(documento.delete(ESCONDIDO).length) }
  end

  def telefone?(bloco)
    bloco.length == TAMANHO_DO_CPF && bloco.count(ESCONDIDO) == 3 && bloco.start_with?(*TELEFONES_DE_SERVICO)
  end

  # Os blocos seguidos, de `desde` em diante, que juntos têm os pedaços de um CPF ou de um CNPJ.
  def documentos_nos(blocos, desde:)
    seguidos = (desde..PEDACOS_DE_DOCUMENTO.map(&:size).max).flat_map { |quantos| blocos.each_cons(quantos).map(&:flatten) }
    seguidos.select { |juntos| pedacos_de_documento?(juntos.map(&:length)) }.map(&:join)
  end

  # Todo corte cai num corte do CPF ou do CNPJ.
  def pedacos_de_documento?(tamanhos)
    tamanhos.none?(&:zero?) && PEDACOS_DE_DOCUMENTO.any? do |inteiro|
      tamanhos.sum == inteiro.sum && (cortes(tamanhos) - cortes(inteiro)).empty?
    end
  end

  def cortes(tamanhos) = tamanhos.each_index.map { |indice| tamanhos.first(indice + 1).sum }

  # Os pedaços de cada bloco de número; o bloco que não é número interrompe a sequência.
  def pedacos_dos_blocos
    blocos.zip(numeros).map { |bloco, numero| numero ? bloco.tr('/-', '..').split('.') : [''] }
  end

  # As palavras de cada linha com texto, de duas em duas linhas seguidas.
  def pares_de_linhas
    @texto.lines.map(&:split).reject(&:empty?).each_cons(2)
  end

  # [centavos, com cifrão?] de cada bloco de dinheiro.
  def dinheiro
    @dinheiro ||= blocos.each_index.filter_map { |indice| dinheiro_em(indice) }
  end

  def dinheiro_em(indice)
    bloco = blocos[indice]
    colado = bloco.start_with?(CIFRAO)
    valor = em_centavos(colado ? bloco.delete_prefix(CIFRAO) : bloco)
    [valor, colado || anterior(indice) == CIFRAO] unless valor.nil? || [anterior(indice), blocos[indice + 1]].include?(PORCENTO)
  end

  def anterior(indice)
    blocos[indice - 1] if indice.positive?
  end

  def em_blocos(texto)
    texto.tr(FORA_DO_BLOCO, ' ').split.filter_map { |bloco| sem_pontas(bloco) }
  end

  def sem_pontas(bloco)
    letras = bloco.chars
    inicio = letras.index { |letra| PONTAS.exclude?(letra) }
    return if inicio.nil?

    fim = letras.rindex { |letra| PONTAS.exclude?(letra) }
    bloco[inicio..fim]
  end

  def seguidos_desde?(inicio, digitos)
    resto = digitos
    (inicio...numeros.size).each do |indice|
      numero = numeros[indice]
      return false if numero.nil? || !resto.start_with?(numero)

      resto = resto.delete_prefix(numero)
      return true if resto.empty?
    end
    false
  end

  def em_centavos(bloco)
    return unless bloco.delete(DE_DINHEIRO).empty?

    reais, centavos, sobra = bloco.split(VIRGULA, 3)
    reais = reais.to_s.delete(PONTO)
    return if sobra || reais.empty? || centavos.to_s.length != CASAS_DOS_CENTAVOS || centavos.include?(PONTO)

    (reais.to_i * CENTAVOS_POR_REAL) + centavos.to_i
  end
end
