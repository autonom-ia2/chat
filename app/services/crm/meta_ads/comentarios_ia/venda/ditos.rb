# Vender na conversa (#4010): os números e os endereços que um texto diz, para conferir um texto contra outro (Trechos). O número vai
# sem o que vem colado ("R$97" é o dinheiro 97; "12x", 12 vezes), e o endereço, inteiro.
module Crm::MetaAds::ComentariosIa::Venda::Ditos
  PEDACOS = Crm::MetaAds::ComentariosIa::Pedacos
  MOEDAS = %w[$ € £].freeze
  MOEDA_DEPOIS = %w[reais real].freeze
  VALORES = %i[dinheiro porcento vezes].freeze

  # tipo: :dinheiro, :porcento, :vezes, :numero ou :endereco.
  Dito = Struct.new(:tipo, :texto) do
    def valor? = VALORES.include?(tipo)
    def com(outro) = self.class.new(outro, texto)
  end

  module_function

  def de(texto)
    pedacos = PEDACOS.de(texto)
    pedacos.each_with_index.filter_map do |pedaco, vez|
      next Dito.new(:endereco, so_o_endereco(pedaco)) if endereco?(pedaco)

      lido = numero(pedaco)
      Dito.new(tipo_do(pedaco, vez.zero? ? '' : pedacos[vez - 1], pedacos[vez + 1].to_s), lido) if lido
    end
  end

  def tipo_do(pedaco, antes, depois)
    return :porcento if pedaco.include?('%') || depois == '%'
    return :dinheiro if moeda?(pedaco) || moeda_antes?(antes) || MOEDA_DEPOIS.include?(depois.downcase)

    vezes?(pedaco) ? :vezes : :numero
  end

  def moeda?(pedaco)
    MOEDAS.any? { |moeda| pedaco.include?(moeda) }
  end

  def moeda_antes?(pedaco)
    moeda?(pedaco) && numero(pedaco).nil?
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

  # Sem o emoji colado: "👉casalume.example".
  def so_o_endereco(pedaco)
    letras = pedaco.chars
    letras.shift until letras.empty? || do_endereco?(letras.first)
    letras.pop until letras.empty? || do_endereco?(letras.last)
    letras.join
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
