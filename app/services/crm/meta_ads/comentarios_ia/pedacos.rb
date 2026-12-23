# Comparar um texto pedaço por pedaço, sem expressão regular: o que sobra de cada palavra sem a pontuação em volta, e se um
# trecho está inteiro no texto ("R$ 97" não está inteiro em "R$ 970"). Da Escrita (#3306) e da Venda (#4010).
module Crm::MetaAds::ComentariosIa::Pedacos
  # O que pode estar colado a um link ou valor e não faz parte dele.
  PONTUACAO = '.,;:!?()[]"\'“”*'.freeze
  # Dentro de um número, não o terminam: "1.497,00".
  DO_NUMERO = %w[. ,].freeze

  module_function

  def de(texto)
    texto.to_s.split.map { |pedaco| limpo(pedaco) }.reject(&:empty?)
  end

  def limpo(pedaco)
    letras = pedaco.chars
    letras.shift while letras.any? && PONTUACAO.include?(letras.first)
    letras.pop while letras.any? && PONTUACAO.include?(letras.last)
    letras.join
  end

  # O trecho aparece no texto sem ser parte de um número ou de uma palavra maior.
  def inteiro?(texto, trecho)
    return false if trecho.empty?

    inicio = -1
    while (inicio = texto.index(trecho, inicio + 1))
      return true if inteiro_em?(texto, inicio, trecho.length)
    end
    false
  end

  def inteiro_em?(texto, inicio, tamanho)
    antes = texto[[inicio - 2, 0].max...inicio].chars.reverse
    depois = texto[inicio + tamanho, 2].to_s.chars
    !continua?(*antes) && !continua?(*depois)
  end

  # vizinho: o caractere colado ao trecho. seguinte: o que vem depois dele, afastando-se do trecho.
  def continua?(vizinho = nil, seguinte = nil)
    return false if vizinho.nil?

    digito?(vizinho) || letra?(vizinho) || (DO_NUMERO.include?(vizinho) && digito?(seguinte))
  end

  def digito?(caractere)
    caractere.present? && caractere.between?('0', '9')
  end

  def letra?(caractere)
    caractere.present? && caractere.upcase != caractere.downcase
  end
end
