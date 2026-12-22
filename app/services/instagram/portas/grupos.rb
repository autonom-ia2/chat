# O formato das perguntas prontas na Meta (#4012): um grupo por idioma, cada um com as perguntas (`call_to_actions`). Nós
# publicamos um grupo só, o `default`, que vale para todo mundo; outra ferramenta pode ter publicado mais de um.
module Instagram::Portas::Grupos
  IDIOMA = 'default'.freeze
  # O começo do `payload` das nossas perguntas: é por ele que sabemos se o que está no Instagram fomos nós que pusemos.
  NOSSO = 'c2y-pergunta-'.freeze

  module_function

  # Da resposta da leitura. nil quando ela não veio no formato que conhecemos: para quem chama, é como não ter lido, e sem
  # ler não se publica. Lista vazia: não há perguntas no Instagram.
  def da_leitura(data)
    lista = data.to_h['data']
    return unless lista.is_a?(Array) && lista.all?(Hash)

    grupos = lista.flat_map { |item| item.key?('ice_breakers') ? item['ice_breakers'] : [item] }.compact_blank
    grupos if grupos.all? { |grupo| grupo?(grupo) }
  end

  def grupo?(grupo)
    acoes = grupo['call_to_actions'] if grupo.is_a?(Hash)
    acoes.is_a?(Array) && acoes.all?(Hash)
  end

  def de(perguntas)
    acoes = perguntas.each_with_index.map { |pergunta, indice| { 'question' => pergunta, 'payload' => "#{NOSSO}#{indice + 1}" } }
    [{ 'call_to_actions' => acoes, 'locale' => IDIOMA }]
  end

  # O texto que a pessoa vê: o do idioma padrão ou, sem ele, o do primeiro.
  def textos(grupos)
    perguntas(grupos).filter_map { |acao| acao['question'].to_s.squish.presence }
  end

  def nossos?(grupos)
    perguntas(grupos).any? && perguntas(grupos).all? { |acao| acao['payload'].to_s.start_with?(NOSSO) }
  end

  def perguntas(grupos)
    lista = Array(grupos)
    (lista.find { |grupo| grupo['locale'] == IDIOMA } || lista.first).to_h['call_to_actions'].to_a
  end
end
