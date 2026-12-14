# A trava que não depende do modelo (#3700): o texto que a visão escreve sobre uma foto passa por aqui antes de ser
# gravado no anexo. O pedido já manda não copiar número de cartão nem CPF; isto pega o que escapar.
#
# Um número é uma sequência de dígitos que pode ter até MAX_SEPARADORES separadores (espaço, espaço não separável,
# quebra de linha, tabulação, hífen ou ponto) entre os grupos, como se escreve um cartão ("4111 1111 1111 1111") ou
# um CPF ("123.456.789-09"):
#   - 14 a 19 dígitos que passam no Luhn: número de cartão. Vira "[cartão final NNNN]", os quatro últimos, que
#     bastam para a equipe e a IA saberem de qual cartão se fala. (O cartão de 13 dígitos é raro e se confundiria
#     com o telefone com DDI.)
#   - com `cpf: true`, 11 dígitos com os dois dígitos verificadores do CPF certos: vira "[número terminado em NN]".
#     Pode pegar um telefone por acaso (1 em 100); o texto não diz que é CPF, só esconde.
# Sequência que começa depois de "+" começa com um telefone, que fica; o resto dela ainda é examinado. Sem regex:
# percorre os caracteres.
module Crm::Ai::NumerosSensiveis
  CARTAO_FINAL = '[cartão final %<final>s]'.freeze
  FINAL = '[número terminado em %<final>s]'.freeze
  SEPARADORES = [' ', "\u00A0", "\u202F", "\n", "\r", "\t", '-', '.'].freeze
  MAX_SEPARADORES = 3
  CARTAO = (14..19)
  # O texto que a visão gravou no anexo: a descrição (esconde cartão e CPF) e a transcrição do Guia (só cartão).
  GRAVADOS = { 'ai_caption' => true, 'guia_texto_da_imagem' => false }.freeze

  module_function

  def ocultar(texto, cpf: false)
    return texto if texto.blank?

    letras = texto.chars
    saida = +''
    resto = 0
    trechos(letras, cpf).each do |inicio, fim, troca|
      saida << letras[resto...inicio].join << troca
      resto = fim
    end
    saida << letras[resto..].join
  end

  # [[início, fim (exclusivo), troca]] do que esconder, em posições de `letras`. O número é a sequência inteira ou,
  # quando a sequência pegou um grupo curto (até 4 dígitos) colado numa ponta, ela sem esse grupo: o código de
  # segurança depois do cartão ("4111 1111 1111 1111 123"), o DDD antes de um número. Pedaços do meio de uma sequência
  # longa (linha digitável, chave da nota) não são testados: um em dez passaria no Luhn por acaso.
  def trechos(letras, cpf)
    sequencias(letras).flat_map do |grupos|
      telefone = grupos.first.first.positive? && letras[grupos.first.first - 1] == '+'
      # Depois de um telefone, um CPF colado nele seria parte do telefone: só cartão.
      achados_em(letras, grupos, telefone, cpf && !telefone)
    end
  end

  # Nada na sequência inteira: ela pode juntar dois números em linhas diferentes (dois cartões, um embaixo do outro).
  # Corta nas quebras de linha e examina cada linha. Só nelas: cortar no espaço duplo deixaria pedaços de uma linha
  # digitável testados um a um, e um em dez passaria no Luhn por acaso.
  def achados_em(letras, grupos, telefone, cpf)
    achado = candidatos(grupos, telefone).lazy.filter_map { |parte| achado(parte, cpf) }.first
    return [achado] if achado

    pedacos = pedacos(letras, grupos)
    pedacos.size > 1 ? pedacos.flat_map { |pedaco| achados_em(letras, pedaco, false, cpf) } : []
  end

  def pedacos(letras, grupos)
    grupos.slice_when do |anterior, seguinte|
      entre = letras[anterior[1]...seguinte.first]
      entre.include?("\n") || entre.include?("\r")
    end.to_a
  end

  def achado(parte, cpf)
    com_codigo = cartao_com_codigo(parte)
    return com_codigo if com_codigo

    troca = troca_de(parte.map(&:last).join, cpf)
    [parte.first.first, parte.last[1], troca] if troca
  end

  # O cartão seguido do código de segurança (3 dígitos; 4 no cartão de 15, o Amex): os finais vêm do cartão, e o
  # código some junto. Testado antes da sequência inteira, que passaria no Luhn por acaso uma vez em dez e daria os
  # finais errados. Grupo de 4 depois de outro tamanho fica de fora: seria o último grupo de um cartão comum.
  def cartao_com_codigo(parte)
    return if parte.size < 2

    cartao = parte[0...-1].map(&:last).join
    codigo = parte.last.last.size
    return unless codigo <= 3 || (codigo == 4 && cartao.size == 15)

    troca = troca_de(cartao, false)
    [parte.first.first, parte.last[1], troca] if troca
  end

  # Depois de "+", o começo é o telefone: só os finais da sequência que deixam o telefone de fora, primeiro os que vão
  # até o fim (o cartão inteiro depois do telefone), depois os sem o grupo curto do fim.
  def candidatos(grupos, telefone)
    return aparados(grupos) unless telefone

    finais = (1...grupos.size).map { |inicio| grupos[inicio..] }
    finais + finais.filter_map { |final| final[0...-1] if final.size > 1 && final.last.last.size <= 4 }
  end

  def aparados(grupos)
    lista = [grupos]
    return lista if grupos.size < 2

    lista << grupos[0...-1] if grupos.last.last.size <= 4
    lista << grupos[1..] if grupos.first.last.size <= 4
    lista
  end

  # Para o que foi gravado antes do #3700 (rails autonomia:midia:ocultar_cartoes). Sem `aplicar`, só conta.
  # -> { lidos:, com_numero: }
  def ocultar_gravados(aplicar: false)
    contagem = { lidos: 0, com_numero: 0 }
    Attachment.where('meta ?| array[:chaves]', chaves: GRAVADOS.keys).find_each do |anexo|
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
    return format(CARTAO_FINAL, final: digitos[-4..]) if CARTAO.cover?(digitos.size) && luhn?(digitos)

    format(FINAL, final: digitos[-2..]) if cpf && digitos.size == 11 && cpf?(digitos)
  end

  # Cada sequência é a lista dos seus grupos de dígitos: [[início, fim (exclusivo), dígitos], ...].
  def sequencias(letras)
    lista = []
    posicao = 0
    while posicao < letras.size
      if digito?(letras[posicao])
        grupos = sequencia_em(letras, posicao)
        lista << grupos
        posicao = grupos.last[1]
      else
        posicao += 1
      end
    end
    lista
  end

  def sequencia_em(letras, inicio)
    grupos = []
    loop do
      fim = inicio
      fim += 1 while digito?(letras[fim])
      grupos << [inicio, fim, letras[inicio...fim].join]
      proximo = fim
      proximo += 1 while proximo - fim < MAX_SEPARADORES && SEPARADORES.include?(letras[proximo])
      break if proximo == fim || !digito?(letras[proximo])

      inicio = proximo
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
