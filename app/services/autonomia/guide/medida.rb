# O número que uma vigia tira de uma leitura da conta (#935).
#
# A leitura é a mesma de `ler_da_conta`: o corpo JSON que a tela recebe. Daqui sai um número só, por
# um de quatro jeitos declarados na vigia, sem nenhum conhecimento do que a leitura é:
#
# - `contagem`: quantos itens (com `onde`, só os que têm aqueles valores);
# - `soma` e `maior`: de um campo numérico dos itens (`maior` também diz qual item);
# - `valor`: um número da própria resposta.
#
# Os itens são a lista da resposta: ela mesma, o `payload` ou a primeira lista que a resposta tiver.
# O campo desce por ponto ("disparos.ultimas_24h"). Nada de texto sai daqui: só número e id.
class Autonomia::Guide::Medida
  Resultado = Struct.new(:valor, :item_id, keyword_init: true)
  DA_LISTA = %w[contagem soma maior].freeze

  def initialize(medida)
    @tipo = medida['tipo'].to_s
    @campo = medida['campo'].to_s
    @onde = medida['onde'].to_h
  end

  # nil quando a resposta não tem o que a medida pede.
  def de(corpo)
    return numero(corpo)&.then { |valor| Resultado.new(valor: valor) } if @tipo == 'valor'

    lista = itens(corpo)
    send(@tipo, lista) if lista && DA_LISTA.include?(@tipo)
  end

  # A resposta tem o que a medida pede? Campo que veio vazio serve: muita leitura só traz o número depois do primeiro
  # movimento, e a vigia mede quando ele aparecer (#4081). Lista vazia também. O que não serve é o campo que não existe.
  # A chave do `onde` não entra: muita leitura só a traz em alguns itens.
  def cabe_em?(corpo)
    return tem_o_campo?(corpo, @campo.split('.')) if @tipo == 'valor'

    lista = lista_de(corpo)
    return !lista.nil? if @tipo == 'contagem' || lista.blank?

    lista.any? { |item| tem_o_campo?(item, @campo.split('.')) }
  end

  private

  def contagem(lista) = Resultado.new(valor: lista.size)

  def soma(lista)
    Resultado.new(valor: lista.sum { |item| numero(item) || 0 }) unless sem_numero?(lista)
  end

  # Os itens vieram e nenhum tem o número: ainda não há o que medir. Zero aqui faria o "abaixo de" avisar à toa.
  def sem_numero?(lista) = lista.any? && lista.none? { |item| numero(item) }

  # Vazio no meio do caminho também serve: não dá para saber o que viria dentro.
  def tem_o_campo?(objeto, chaves)
    return objeto.nil? || objeto.is_a?(Numeric) if chaves.empty?
    return false unless objeto.is_a?(Hash) && objeto.key?(chaves.first)

    dentro = objeto[chaves.first]
    dentro.nil? || tem_o_campo?(dentro, chaves.drop(1))
  end

  def itens(corpo)
    lista = lista_de(corpo)
    lista&.select { |item| item.is_a?(Hash) && @onde.all? { |chave, valor| item[chave] == valor } }
  end

  def lista_de(corpo)
    return corpo if corpo.is_a?(Array)
    return unless corpo.is_a?(Hash)
    return corpo['payload'] if corpo['payload'].is_a?(Array)

    corpo.values.find { |valor| valor.is_a?(Array) }
  end

  # O maior e qual item é; lista vazia, zero.
  def maior(lista)
    return if sem_numero?(lista)

    item = lista.select { |candidato| numero(candidato) }.max_by { |candidato| numero(candidato) }
    return Resultado.new(valor: 0) if item.nil?

    Resultado.new(valor: numero(item), item_id: (item['id'] if item['id'].is_a?(Integer)))
  end

  def numero(objeto)
    valor = @campo.split('.').reduce(objeto) { |atual, chave| atual.is_a?(Hash) ? atual[chave] : nil }
    valor.is_a?(Numeric) ? valor : nil
  end
end
