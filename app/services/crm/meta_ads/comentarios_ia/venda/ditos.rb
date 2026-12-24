# Vender na conversa (#4010): os números e os endereços que um texto diz, para conferir um texto contra outro (Trechos). O número vai
# sem o que vem colado ("18h" é 18; "12x", 12 vezes), o dinheiro leva a moeda e a grandeza ("R$97 mil" não é "R$ 97" nem "€ 97 mil"), e
# o endereço vai inteiro. A mesma hora e o mesmo dia contam como iguais, escritos de um jeito ou de outro ("15:00" e "15h"). A hora tem tipo
# próprio: o dia 16 do calendário não autoriza "16h".
module Crm::MetaAds::ComentariosIa::Venda::Ditos
  PEDACOS = Crm::MetaAds::ComentariosIa::Pedacos
  MOEDAS = %w[$ € £].freeze
  REAL = 'R$'.freeze
  MOEDA_DEPOIS = %w[reais real].freeze
  # As que o número sem moeda pode ganhar na fala.
  TODAS = [REAL, '$', 'US$', '€', '£'].freeze
  GRANDEZAS = %w[mil milhão milhões].freeze
  VALORES = %i[dinheiro porcento vezes].freeze
  HORAS = %w[h hs hr hrs hora horas am pm].freeze
  ANTES_DA_HORA = %w[às das].freeze
  # "10 da manhã". "Dia 10 de manhã" é dia.
  PERIODOS = %w[manhã tarde noite madrugada].freeze
  JUNTAM = %w[ou e].freeze
  DIAS = %w[dia dias].freeze
  MESES = %w[janeiro fevereiro março abril maio junho julho agosto setembro outubro novembro dezembro].freeze
  # O número escrito vale como hora, e a hora como número. O dia do mês (Fontes) só vale como número.
  TAMBEM = { numero: :hora, hora: :numero, dia: :numero }.freeze

  # tipo: :dinheiro, :porcento, :vezes, :hora, :numero ou :endereco; só nas fontes, :dia.
  Dito = Struct.new(:tipo, :texto, :moeda) do
    def valor? = VALORES.include?(tipo)
    # E-mail e perfil não são site; "youtube.com/@curso" é.
    def site? = tipo == :endereco && (texto.exclude?('@') || texto.include?('/'))
    def sem_moeda = self.class.new(:numero, texto)
  end

  module_function

  def de(texto)
    pedacos = PEDACOS.de(texto)
    lidos = pedacos.each_with_index.map do |pedaco, vez|
      next Dito.new(:endereco, so_o_endereco(pedaco)) if endereco?(pedaco)

      ler(pedaco, vez.zero? ? '' : pedacos[vez - 1], pedacos[vez + 1, 2].to_a)
    end
    as_duas_horas(pedacos, lidos).compact
  end

  # "10 ou 11 da manhã" e "às 10 ou 11": as duas são hora. Em "dia 6 e 10h" e "às 10h ou 7 às 15h", o 6 e o 7 são dia.
  def as_duas_horas(pedacos, lidos)
    juntas = pedacos.each_index.select { |vez| vez.positive? && JUNTAM.include?(pedacos[vez].downcase) }
    juntas.each do |vez|
      um, outro = lidos.values_at(vez - 1, vez + 1)
      tambem_e_hora(um, outro) unless vez > 1 && DIAS.include?(pedacos[vez - 2].downcase)
      tambem_e_hora(outro, um) unless dia_antes_de?(*pedacos[vez + 2, 2])
    end
    lidos
  end

  # "7 às 15h", "7 de janeiro" e "7 de jan."; "10 de hoje" e "10 de manhã" são hora.
  def dia_antes_de?(seguinte = nil, outro = nil)
    seguinte == 'às' || (seguinte == 'de' && mes?(palavra(outro)))
  end

  def mes?(nome)
    MESES.any? { |mes| nome == mes || nome == mes.first(3) }
  end

  def tambem_e_hora(dito, par)
    dito.tipo = :hora if par&.tipo == :hora && dito&.tipo == :numero && PEDACOS.so_digitos?(dito.texto)
  end

  # O que estes ditos deixam a fala dizer.
  def autorizam(ditos)
    tambem = ditos.select { |dito| TAMBEM.key?(dito.tipo) }.map { |dito| Dito.new(TAMBEM[dito.tipo], dito.texto) }
    ditos + tambem + ditos.select { |dito| dito.tipo == :hora }.filter_map { |dito| no_relogio_de_doze(dito) }
  end

  # "16:30" também é "4:30" da tarde. Só como hora: 16h não autoriza "4 aulas".
  def no_relogio_de_doze(dito)
    hora, *minutos = dito.texto.split(':')
    Dito.new(:hora, [hora.to_i - 12, *minutos].join(':')) if hora.to_i.between?(13, 23)
  end

  def ler(pedaco, antes, depois)
    lido = numero(pedaco)
    return if lido.nil?

    moeda = moeda_de(pedaco) || moeda_antes(antes) || moeda_depois(depois)
    return Dito.new(:dinheiro, "#{lido}#{grandeza(pedaco, lido, depois.first)}", moeda) if moeda

    tipo = sem_moeda(pedaco, antes, depois)
    Dito.new(tipo, tipo.in?(%i[numero hora]) ? de_um_jeito_so(lido) : lido)
  end

  # "15:00", "15h00" e "15h" são 15; "09/01" é "9/1".
  def de_um_jeito_so(lido)
    hora = lido.downcase.tr('h', ':').split(':')
    return [hora.first.to_i, *(hora.drop(1) unless hora.drop(1).all?('00'))].join(':') if so_numeros?(hora)

    dia = lido.split('/')
    so_numeros?(dia) ? dia.map(&:to_i).join('/') : lido
  end

  def so_numeros?(partes)
    partes.any? && partes.all? { |parte| PEDACOS.so_digitos?(parte) }
  end

  def sem_moeda(pedaco, antes, depois)
    return :porcento if pedaco.include?('%') || depois.first == '%'

    return :vezes if vezes?(pedaco)

    hora?(pedaco, antes, depois) ? :hora : :numero
  end

  # "16h", "16h30", "16:00", "16 horas", "4pm", "às 16", "das 16" e "10 da manhã".
  def hora?(pedaco, antes = nil, depois = [])
    lido = numero(pedaco)
    partes = lido.downcase.tr('h', ':').split(':')
    return false unless so_numeros?(partes)

    partes.many? || ANTES_DA_HORA.include?(antes.to_s.downcase) || HORAS.include?(colado(pedaco, lido)) || hora_depois?(depois)
  end

  def hora_depois?(depois)
    seguinte, periodo = depois.map { |pedaco| palavra(pedaco) }
    HORAS.include?(seguinte) || (seguinte == 'da' && PERIODOS.include?(periodo))
  end

  # Em "R$ 97 10 aulas", a moeda é só do 97.
  def moeda_antes(antes)
    moeda_de(antes) if numero(antes).nil?
  end

  # O símbolo com as letras coladas antes dele: "R$", "US$", "€".
  def moeda_de(pedaco)
    letras = pedaco.chars
    onde = letras.index { |letra| MOEDAS.include?(letra) }
    onde && (letras[0...onde].reverse.take_while { |letra| PEDACOS.letra?(letra) }.reverse.join.upcase + letras[onde])
  end

  # "97 reais", "97 mil reais".
  def moeda_depois(depois)
    palavra = GRANDEZAS.include?(depois.first&.downcase) ? depois.second : depois.first
    REAL if MOEDA_DEPOIS.include?(palavra&.downcase)
  end

  # "97k" e "97 mil" não são 97.
  def grandeza(pedaco, lido, depois)
    colado(pedaco, lido).presence || (depois.downcase if GRANDEZAS.include?(depois&.downcase))
  end

  # As letras coladas depois do número: "16h😊" é "h".
  def colado(pedaco, lido) = palavra(pedaco.split(lido, 2).last)

  def palavra(texto)
    texto.to_s.chars.take_while { |letra| PEDACOS.letra?(letra) }.join.downcase
  end

  # O número sem moeda, sozinho: a dona escreveu "Mentoria 497".
  def dinheiro_sem_moeda(texto)
    pedacos = PEDACOS.de(texto)
    return [] unless pedacos.one? && numero(pedacos.first) == pedacos.first

    TODAS.map { |moeda| Dito.new(:dinheiro, pedacos.first, moeda) }
  end

  def vezes?(pedaco)
    pedaco.downcase.end_with?('x') && PEDACOS.so_digitos?(pedaco.chop)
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

  # Sem o emoji nem o rótulo colado: "👉casalume.example", "Link:https://casalume.example".
  def so_o_endereco(pedaco)
    letras = sem_rotulo(pedaco).chars
    letras.shift until letras.empty? || do_endereco?(letras.first)
    letras.pop until letras.empty? || do_endereco?(letras.last)
    letras.join
  end

  def sem_rotulo(pedaco)
    return pedaco unless pedaco.include?(':')

    rotulo, _, resto = pedaco.partition(':')
    return pedaco if resto.start_with?('//') || endereco?(rotulo) || !endereco?(resto)

    resto
  end

  def do_endereco?(letra)
    letra.ascii_only? || PEDACOS.letra?(letra)
  end

  def site?(pedaco)
    pedaco.include?('://') || pedaco.tr('/?#:', ' ').split.any? { |parte| nome_de_site?(so_o_endereco(parte)) }
  end

  # "casalume.example": nomes separados por ponto, e o último só de letras.
  def nome_de_site?(parte)
    nomes = parte.split('.')
    return false if nomes.size < 2 || nomes.any?(&:empty?)

    nomes.last.length > 1 && nomes.last.each_char.all? { |letra| PEDACOS.letra?(letra) }
  end
end
