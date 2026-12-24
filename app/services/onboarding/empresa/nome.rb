# Compara nomes de empresa sem chute (#4087): "Pneus Sul" bate com "PNEUS SUL COMERCIO DE PNEUS LTDA" e com o domínio
# "pneussul". Regra própria do cadastro novo: o matcher da Prospecção exige cidade e UF, que aqui não existem.
module Onboarding::Empresa::Nome
  Normalization = Autonomia::Prospecting::Research::Normalization
  SEM_PESO = %w[ltda me epp mei eireli sa s a cia o os as e de da do das dos em com].freeze
  SIGLAS = %w[ltda me epp mei eireli sa].freeze
  MINUSCULAS = %w[de da do das dos e em].freeze
  # Nome curto cabe dentro de qualquer outro: só vale igual.
  MENOR_NOME = 4
  MENOR_COMECO = 6

  module_function

  def palavras(valor)
    Normalization.text(valor).split - SEM_PESO
  end

  def junto(valor)
    palavras(valor).join
  end

  # "Casa do Pneu Ltda" -> "casadopneu", como no endereço do site.
  def colado(valor)
    (Normalization.text(valor).split - SIGLAS).join
  end

  def bate?(nome, oficial)
    palavras_batem?(nome, oficial) || colados_batem?(nome, oficial)
  end

  def colados_batem?(nome, oficial)
    menor, maior = [colado(nome), colado(oficial)].sort_by(&:length)
    menor.length >= MENOR_COMECO && maior.start_with?(menor)
  end

  def palavras_batem?(nome, oficial)
    menor, maior = [palavras(nome), palavras(oficial)].sort_by { |lista| lista.join.length }
    return false if menor.empty?
    return true if menor.join == maior.join
    return false if menor.join.length < MENOR_NOME

    (menor - maior).empty?
  end

  # O nome da pessoa está no quadro da empresa? Nome e último sobrenome iguais e nenhum nome do meio diferente.
  def mesma_pessoa?(nome, socio)
    menor, maior = [palavras(nome), palavras(socio)].sort_by(&:size)
    menor.size >= 2 && menor.first == maior.first && menor.last == maior.last && (menor - maior).empty?
  end

  # "PNEUS SUL LTDA" -> "Pneus Sul".
  def para_mostrar(valor)
    partes = valor.to_s.split
    partes.pop while partes.size > 1 && %w[ltda me epp eireli s/a s.a. sa ltda. -].include?(partes.last.downcase)
    return partes.join(' ') unless partes.join == partes.join.upcase

    partes.each_with_index.map { |parte, i| i.positive? && MINUSCULAS.include?(parte.downcase) ? parte.downcase : parte.capitalize }.join(' ')
  end
end
