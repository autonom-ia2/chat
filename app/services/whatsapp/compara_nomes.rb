# #4260 — compara o nome do painel com o que o WhatsApp mostra (agenda do celular ou perfil), sempre por texto exato
# depois de normalizar: sem acento, sem maiúscula, e só com letras e números. Não tenta adivinhar o sentido do nome.
#
# relacao(painel, outro):
#   :igual         o mesmo nome, ou só muda acento e maiúscula sem o outro estar mais bem escrito
#   :mal_escrito   o mesmo nome, e o outro tem os acentos ou as maiúsculas que faltam no painel
#   :pedaco        o painel é um pedaço do outro ("Maria" e "Maria Souza"), em palavras inteiras
#   :mais_completo o outro é um pedaço do painel
#   :outro         nenhum contém o outro
module Whatsapp::ComparaNomes
  ACENTOS = "\u0300-\u036f".freeze
  # Do hebraico ao khmer, e o japonês, o chinês e o coreano: letra que não tem maiúscula. Emoji e pontuação ficam fora.
  ALFABETOS_SEM_MAIUSCULA = [0x0590..0x1FFF, 0x3040..0xD7FF].freeze
  # O nome do WhatsApp diz algo que o painel não diz.
  DIFERENTES = %i[mal_escrito pedaco outro].freeze

  module_function

  def relacao(painel, outro)
    atual = normal(painel)
    novo = normal(outro)
    return :igual if painel.to_s.squish == outro.to_s.squish
    return :outro if [atual, novo].any?(&:empty?)
    return mais_bem_escrito?(outro, painel) ? :mal_escrito : :igual if atual == novo

    pedaco_de_qual(atual, novo)
  end

  def pedaco_de_qual(atual, novo)
    return :mais_completo if contem?(atual, novo)

    contem?(novo, atual) ? :pedaco : :outro
  end

  # Dois nomes só de símbolos só são o mesmo se forem iguais.
  def mesmo?(nome, outro)
    normal(nome).present? ? normal(nome) == normal(outro) : nome.to_s.squish == outro.to_s.squish
  end

  # Número no nome costuma ser código da equipe ou telefone: esse nome é sugerido, nunca posto sozinho.
  def com_numero?(nome)
    nome.to_s.count('0-9٠-٩۰-۹').positive?
  end

  def normal(nome)
    sem_acento(nome).downcase.each_char.map { |letra| letra_ou_numero?(letra) ? letra : ' ' }.join.squish
  end

  def contem?(maior, menor)
    " #{maior} ".include?(" #{menor} ")
  end

  # "José" no lugar de "Jose"; "Maria Souza" no lugar de "MARIA SOUZA". Nunca o contrário.
  def mais_bem_escrito?(novo, atual)
    diferenca = acentos(novo) <=> acentos(atual)
    return diferenca.positive? unless diferenca.zero?

    uma_caixa_so?(atual) && !uma_caixa_so?(novo)
  end

  def acentos(nome)
    nome.to_s.unicode_normalize(:nfd).count(ACENTOS)
  end

  def sem_acento(nome)
    nome.to_s.unicode_normalize(:nfd).delete(ACENTOS)
  end

  def uma_caixa_so?(nome)
    [nome.to_s.upcase, nome.to_s.downcase].include?(nome.to_s)
  end

  def letra_ou_numero?(letra)
    letra.upcase != letra.downcase || letra.between?('0', '9') || ALFABETOS_SEM_MAIUSCULA.any? { |faixa| faixa.cover?(letra.ord) }
  end
end
