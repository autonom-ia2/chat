# Um registro grande demais para uma leitura só, dividido em partes (#4082): a conversa com as mensagens dentro, o funil com
# as etapas, os motivos de uma revisão. Antes o texto era cortado no meio e o resto não tinha como ser lido.
#
# Cada parte é um JSON inteiro, e juntas elas são o registro todo. O que não cabe desce um nível, com o caminho no nome:
# `mensagens` vira uma lista por parte, e o texto enorme de um item vira `mensagens[3].content`, em pedaços.
class Autonomia::Guide::EmPartes
  # O lugar do aviso, com folga para os números.
  NOTA = 250

  # `teto`: o tamanho da resposta inteira, com o aviso.
  def initialize(dados, teto:)
    @dados = dados
    @tamanho = teto - NOTA
  end

  # -> o JSON inteiro, quando cabe; senão a parte `qual`, com o aviso de como ler a seguinte.
  def texto(qual = 1)
    inteiro = JSON.generate(@dados)
    return inteiro if inteiro.length <= @tamanho

    numero = qual.to_i.clamp(1, partes.size)
    "#{JSON.generate(partes[numero - 1])}#{nota(numero)}"
  end

  def partes
    @partes ||= pedacos(@dados).each_with_object([{}]) do |(nome, valor), prontas|
      prontas << {} unless cabe_junto?(prontas.last, nome, valor)
      prontas.last[nome] = valor
    end
  end

  private

  def nota(numero)
    return " [NOTA INTERNA, não repita: esta é a parte #{numero} de #{partes.size}, a última.]" if numero == partes.size

    " [NOTA INTERNA, não repita: esta é a parte #{numero} de #{partes.size}. O resto existe: antes de concluir sobre o todo, " \
      "repita esta chamada com `parte` #{numero + 1}.]"
  end

  # O mesmo nome duas vezes é a continuação de uma lista ou de um texto: vai na parte seguinte.
  def cabe_junto?(parte, nome, valor)
    parte.empty? || (!parte.key?(nome) && custo(parte.merge(nome => valor)) <= @tamanho)
  end

  # -> [[nome, valor]], cada um cabendo sozinho numa parte.
  def pedacos(objeto, dentro_de = nil)
    objeto.flat_map { |campo, valor| dividir([dentro_de, campo].compact.join('.'), valor) }
  end

  def dividir(nome, valor)
    return [[nome, valor]] if custo(nome => valor) <= @tamanho

    case valor
    when Hash then pedacos(valor, nome)
    when Array then da_lista(nome, valor)
    else ::Autonomia::Guide::TextosLongos.fatiar(valor.to_s, @tamanho - custo(nome => '')).map { |pedaco| [nome, pedaco] }
    end
  end

  def da_lista(nome, lista)
    grupo = []
    prontos = []
    lista.each_with_index do |item, posicao|
      if custo(nome => [item]) > @tamanho
        prontos << [nome, grupo] if grupo.any?
        grupo = []
        prontos.concat(dividir("#{nome}[#{posicao}]", item))
        next
      end
      if custo(nome => grupo + [item]) > @tamanho
        prontos << [nome, grupo]
        grupo = []
      end
      grupo += [item]
    end
    grupo.any? ? prontos << [nome, grupo] : prontos
  end

  def custo(dados) = JSON.generate(dados).length
end
