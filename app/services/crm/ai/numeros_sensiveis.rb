# A trava que não depende do modelo (#3700): o texto que a visão escreve sobre uma foto passa por aqui antes de ser
# gravado no anexo. O pedido já manda não copiar número de cartão nem CPF; isto pega o que escapar.
#
# Um número é uma sequência de dígitos que pode ter um separador (espaço, hífen ou ponto) entre os grupos, como se
# escreve um cartão ("4111 1111 1111 1111") ou um CPF ("123.456.789-09"):
#   - 14 a 19 dígitos que passam no Luhn: número de cartão. Vira OMITIDO. (O cartão de 13 dígitos é raro e se
#     confundiria com o telefone com DDI.)
#   - com `cpf: true`, 11 dígitos com os dois dígitos verificadores do CPF certos: vira "[número terminado em NN]".
#     Pode pegar um telefone por acaso (1 em 100); o texto não diz que é CPF, só esconde.
# Sequência que começa depois de "+" é telefone e fica. Sem regex: percorre os caracteres.
module Crm::Ai::NumerosSensiveis
  OMITIDO = '[número de cartão omitido]'.freeze
  FINAL = '[número terminado em %<final>s]'.freeze
  SEPARADORES = [' ', '-', '.'].freeze
  CARTAO = (14..19).freeze
  # O texto que a visão gravou no anexo: a descrição (esconde cartão e CPF) e a transcrição do Guia (só cartão).
  GRAVADOS = { 'ai_caption' => true, 'guia_texto_da_imagem' => false }.freeze

  module_function

  def ocultar(texto, cpf: false)
    return texto if texto.blank?

    saida = +''
    resto = 0
    trechos(texto, cpf).each do |inicio, fim, troca|
      saida << texto[resto...inicio] << troca
      resto = fim
    end
    saida << texto[resto..]
  end

  # [[início, fim (exclusivo), troca]] do que esconder. Dentro de uma sequência ("cartão 4111 1111 1111 1111 123"), o
  # número pode ser só parte dela: tenta os grupos seguidos, do mais longo ao mais curto, a partir de cada grupo.
  def trechos(texto, cpf)
    sequencias(texto).flat_map do |grupos|
      next [] if grupos.first.first.positive? && texto[grupos.first.first - 1] == '+'

      achados = []
      indice = 0
      while indice < grupos.size
        achado = achado_em(grupos, indice, cpf)
        achados << achado.first(3) if achado
        indice = achado ? achado.last + 1 : indice + 1
      end
      achados
    end
  end

  def achado_em(grupos, indice, cpf)
    (grupos.size - 1).downto(indice).each do |ultimo|
      troca = troca_de(grupos[indice..ultimo].map(&:last).join, cpf)
      return [grupos[indice].first, grupos[ultimo][1], troca, ultimo] if troca
    end
    nil
  end

  # Para o que foi gravado antes do #3700 (rails autonomia:midia:ocultar_cartoes). Sem `aplicar`, só conta.
  # -> { lidos:, com_numero: }
  def ocultar_gravados(aplicar: false)
    contagem = { lidos: 0, com_numero: 0 }
    Attachment.where(file_type: :image).where('meta ?| array[:chaves]', chaves: GRAVADOS.keys).find_each do |anexo|
      contagem[:lidos] += 1
      meta = anexo.meta.to_h
      limpo = GRAVADOS.to_h { |chave, cpf| [chave, ocultar(meta[chave], cpf: cpf)] }.compact
      next if limpo.all? { |chave, texto| meta[chave] == texto }

      contagem[:com_numero] += 1
      anexo.update_columns(meta: meta.merge(limpo)) if aplicar # rubocop:disable Rails/SkipsModelValidations
    end
    contagem
  end

  def troca_de(digitos, cpf)
    return OMITIDO if CARTAO.cover?(digitos.size) && luhn?(digitos)

    format(FINAL, final: digitos[-2..]) if cpf && digitos.size == 11 && cpf?(digitos)
  end

  # Cada sequência é a lista dos seus grupos de dígitos: [[início, fim (exclusivo), dígitos], ...].
  def sequencias(texto)
    lista = []
    posicao = 0
    while posicao < texto.size
      if digito?(texto[posicao])
        grupos = sequencia_em(texto, posicao)
        lista << grupos
        posicao = grupos.last[1]
      else
        posicao += 1
      end
    end
    lista
  end

  def sequencia_em(texto, inicio)
    grupos = []
    loop do
      fim = inicio
      fim += 1 while digito?(texto[fim])
      grupos << [inicio, fim, texto[inicio...fim]]
      break unless SEPARADORES.include?(texto[fim]) && digito?(texto[fim + 1])

      inicio = fim + 1
    end
    grupos
  end

  def digito?(caractere)
    !caractere.nil? && caractere.between?('0', '9')
  end

  def luhn?(digitos)
    soma = digitos.reverse.each_char.with_index.sum do |caractere, indice|
      valor = caractere.to_i
      valor *= 2 if indice.odd?
      valor > 9 ? valor - 9 : valor
    end
    (soma % 10).zero?
  end

  def cpf?(digitos)
    return false if digitos.chars.uniq.size == 1

    numeros = digitos.chars.map(&:to_i)
    verificador(numeros.first(9)) == numeros[9] && verificador(numeros.first(10)) == numeros[10]
  end

  def verificador(numeros)
    soma = numeros.each_with_index.sum { |numero, indice| numero * (numeros.size + 1 - indice) }
    resto = (soma * 10) % 11
    resto == 10 ? 0 : resto
  end
end
