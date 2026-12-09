# #1431 (F1, PR 2a #3536) — os blocos do JSON para o corte por seção, pelas chaves:
# - a chave de um objeto ou de uma lista vira título, com o nível da profundidade: o caminho do trecho fica
#   "Documento › clinica › convenios";
# - os campos simples de um objeto viram um parágrafo com um item por campo ("horario: seg a sex");
# - cada objeto de uma lista vira um item com todos os campos juntos ("nome: Previna | carencia_dias: 30"), para o nome e
#   o preço não se separarem; o objeto dentro do item fica no mesmo item, com a chave antes ("precos › mensal: 90");
# - valor vazio (nulo, texto vazio, lista vazia) fica fora; a chave aparece como foi escrita.
# #3536 — o caminho de chaves que se repete em cada campo do item ("precos › mensal") vai até o teto do título da coluna
# (Blocos::MAXIMO_DO_TITULO_DA_COLUNA); passou, ele entra uma vez no item, sozinho, e os campos de dentro vêm sem ele. Cada
# campo gasta o orçamento dos blocos enquanto monta.
module Autonomia::Agents::Knowledge::Processors::JsonBlocos
  include Autonomia::Agents::Knowledge::Processors::Blocos

  ENTRE_CHAVES = ' › '.freeze
  ENTRE_VALORES = ', '.freeze

  private

  def blocos_do_json(dados)
    [].tap { |blocos| acrescentar_valor(blocos, dados, 0) }
  end

  def acrescentar_valor(blocos, valor, profundidade)
    case valor
    when Hash then acrescentar_objeto(blocos, valor, profundidade)
    when Array then acrescentar_lista(blocos, valor.filter_map { |elemento| item_do_json(elemento) })
    else blocos << bloco_de_paragrafo(valor.to_s) if valor.to_s.present?
    end
  end

  def acrescentar_objeto(blocos, objeto, profundidade)
    simples, compostos = objeto.partition { |_, valor| simples?(valor) }
    acrescentar_lista(blocos, simples.filter_map { |chave, valor| campo(chave, valor) })
    compostos.each do |chave, valor|
      next if vazio?(valor)

      blocos << bloco_de_titulo(profundidade + 1, chave.to_s)
      acrescentar_valor(blocos, valor, profundidade + 1)
    end
  end

  def item_do_json(elemento)
    case elemento
    when Hash then pares(elemento).join(ENTRE_CELULAS).presence
    when Array then elemento.filter_map { |dentro| item_do_json(dentro) }.join(ENTRE_VALORES).presence
    else elemento.to_s.presence
    end
  end

  # Os campos do objeto, com o objeto de dentro aberto no mesmo item ("precos › mensal: 90").
  def pares(objeto, prefixo = nil)
    objeto.flat_map do |chave, valor|
      rotulo = [prefixo, chave].compact.join(ENTRE_CHAVES)
      next [campo(rotulo, valor)].compact if simples?(valor)
      next pares_de_dentro(valor, rotulo) if rotulo.length <= MAXIMO_DO_TITULO_DA_COLUNA

      [gastar!(rotulo), *pares_de_dentro(valor, nil)]
    end
  end

  def pares_de_dentro(valor, rotulo)
    return pares(valor, rotulo) if valor.is_a?(Hash)

    valor.flat_map { |dentro| dentro.is_a?(Hash) ? pares(dentro, rotulo) : [campo(rotulo, item_do_json(dentro))].compact }
  end

  def campo(chave, valor)
    texto = valor.is_a?(Array) ? valor.map(&:to_s).compact_blank.join(ENTRE_VALORES) : valor.to_s
    return if texto.blank?

    gastar!(chave.nil? ? texto : "#{chave}: #{texto}")
  end

  def simples?(valor)
    !valor.is_a?(Hash) && (!valor.is_a?(Array) || valor.none? { |dentro| dentro.is_a?(Hash) || dentro.is_a?(Array) })
  end

  def vazio?(valor)
    valor.respond_to?(:empty?) && valor.empty?
  end
end
