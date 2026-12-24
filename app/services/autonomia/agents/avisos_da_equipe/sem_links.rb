# Tira de um texto os links do painel desta conta (#4010), que o modelo pode ter copiado de uma resposta anterior. Sai a frase inteira que
# leva o link, para não sobrar "Abra aqui:" sem nada depois. A frase com preço fica, só sem o link: o preço é a resposta.
# Os outros endereços e o resto do texto ficam como estão.
#
#   SemLinks.new(painel, menos: link).tirar(texto)   `menos` fica, quando está na última frase: é lá que o link do aviso sai
#
# Só método de string: separa por espaço e olha o começo e o fim de cada palavra.
class Autonomia::Agents::AvisosDaEquipe::SemLinks
  PONTUACAO = Autonomia::Agents::Answerer::LinkSemMarca::PONTUACAO_FINAL
  FIM_DE_FRASE = %w[. ! ? …].freeze

  def initialize(painel, menos: nil)
    @painel = painel.downcase
    @menos = menos
  end

  def tirar(texto)
    return texto unless do_painel?(texto)

    sem_as_frases(texto).presence || antes_do_link(texto)
  end

  # Quando a frase com o link é tudo o que há (a pergunta das opções), sai só o link.
  def so_o_link(texto)
    texto.split.reject { |palavra| link_do_painel?(palavra) }.join(' ')
  end

  private

  def sem_as_frases(texto)
    linhas = texto.strip.split("\n")
    linhas.each_with_index.with_object([]) do |(linha, i), ficam|
      next ficam << linha unless do_painel?(linha)

      sobra = frases(linha, ultima: i == linhas.size - 1)
      sobra.any? ? ficam << sobra.join(' ') : tirar_a_chamada(ficam)
    end.join("\n").strip
  end

  # O texto era uma frase só: "Por aqui não chega a ela, veja em https://..." vira "Por aqui não chega a ela."
  def antes_do_link(texto)
    antes = texto.split.take_while { |palavra| !link_do_painel?(palavra) }
    virgula = antes.rindex { |palavra| palavra.end_with?(',') }
    virgula ? "#{antes[0..virgula].join(' ').delete_suffix(',')}." : ''
  end

  def do_painel?(texto) = texto.downcase.include?(@painel)

  # O endereço começa pelo painel. O de outro site que só o cita ("https://loja.example/?volta=https://painel...") não é nosso.
  def link_do_painel?(palavra)
    palavra = palavra.downcase
    onde = palavra.index(@painel)
    onde.present? && [nil, onde].include?(palavra.index('http'))
  end

  # As frases da linha que ficam.
  def frases(linha, ultima:)
    *antes, ultima_frase = separar(linha.split)
    [*antes.map { |frase| sem_link(frase) }, sem_link(ultima_frase, menos: (@menos if ultima))].compact
  end

  # A frase como veio, sem o link, ou nil quando ela sai.
  def sem_link(frase, menos: nil)
    texto = frase.join(' ')
    return texto if links(frase).empty? || links(frase) == [menos]
    return unless texto.include?('$')

    limpa = so_o_link(texto).delete_suffix(':')
    limpa.end_with?(*FIM_DE_FRASE) ? limpa : "#{limpa}."
  end

  # Só o endereço, sem o parêntese da frente nem a pontuação do fim.
  def links(frase)
    frase.select { |palavra| link_do_painel?(palavra) }.map { |palavra| sem_pontuacao(palavra[palavra.downcase.index(@painel)..]) }
  end

  def separar(palavras)
    palavras.slice_when do |uma, outra|
      (uma.end_with?(*FIM_DE_FRASE) && !(uma.equal?(palavras.first) && numero_da_lista?(uma))) || (link_do_painel?(uma) && maiuscula?(outra))
    end.to_a
  end

  # "1." no começo da linha.
  def numero_da_lista?(palavra) = palavra.delete('0-9') == '.'

  def maiuscula?(palavra) = palavra[0] != palavra[0].downcase

  # O link estava sozinho na linha: a frase de cima, que termina em dois-pontos, chamava por ele.
  def tirar_a_chamada(ficam)
    ficam.pop while ficam.last&.strip == ''
    return unless ficam.last&.strip&.end_with?(':')

    sobra = separar(ficam.pop.split)[0...-1]
    ficam << sobra.flatten.join(' ') if sobra.any?
  end

  def sem_pontuacao(palavra)
    palavra = palavra[0...-1] while PONTUACAO.include?(palavra[-1])
    palavra
  end
end
