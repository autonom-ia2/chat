# O nome da ficha é o do segurado que está no PDF? (#4148) A ficha costuma ter menos: só o primeiro nome ("Ana" para "Ana Bela Souza") ou o
# primeiro e o último ("Ana Souza"). "José Souza" e "José Souza Filho" podem ser pai e filho.
module Carteira::NomeDoSegurado
  module_function

  def palavras(texto) = ActiveSupport::Inflector.transliterate(texto.to_s, locale: :en).downcase.split

  def combina?(da_ficha, do_pdf)
    um = palavras(da_ficha)
    outro = palavras(do_pdf)
    return false if um.empty? || outro.empty?

    um == outro.first(1) || (um.values_at(0, -1) == outro.values_at(0, -1) && ((um - outro).empty? || (outro - um).empty?))
  end
end
