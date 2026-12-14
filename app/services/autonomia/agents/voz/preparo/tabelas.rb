# A tabela grande que sai da versão de voz para o backend (#3729, estágio E1 do Voz::Preparo). Por código, sem modelo e
# sem regex: uma sequência de linhas que começam com `|`, cuja segunda é a linha de separação do GFM, é uma tabela de
# markdown. Ela sai só a partir de MINIMA; a menor fica com a voz, que responde sem delegar. Lista com hífen nunca sai:
# na Justos, lista era regra (desenho, R4).
module Autonomia::Agents::Voz::Preparo::Tabelas
  MINIMA = 3_000 # bytes
  DELEGADA = '(Na ligação, a tabela de "%<secao>s" fica com o seu backend: para responder sobre ela, delegue com os ' \
             'dados que o cliente deu. Nunca responda de cabeça.)'.freeze

  module_function

  # [o texto sem as tabelas grandes, as que saíram ({'secao', 'bytes'}), as linhas delas]. O resto vai igual, linha a
  # linha; no lugar de cada tabela, a linha de delegação com o título da seção dela.
  def tirar(fonte)
    partes = { texto: [], tabelas: [], retiradas: [] }
    secao = 'tabela'
    fonte.split("\n").chunk_while { |uma, outra| linha?(uma) && linha?(outra) }.each do |bloco|
      secao = bloco.first.delete('#').strip.presence || secao if bloco.first.start_with?('#')
      grande?(bloco) ? retirar(partes, bloco, secao) : partes[:texto].concat(bloco)
    end
    [partes[:texto].join("\n"), partes[:tabelas], partes[:retiradas]]
  end

  def retirar(partes, bloco, secao)
    partes[:tabelas] << { 'secao' => secao, 'bytes' => bloco.join("\n").bytesize }
    partes[:retiradas].concat(bloco)
    partes[:texto] << format(DELEGADA, secao: secao)
  end

  def linha?(linha)
    linha.lstrip.start_with?('|')
  end

  def grande?(bloco)
    bloco.size >= 2 && linha?(bloco.first) && separacao?(bloco[1]) && bloco.join("\n").bytesize >= MINIMA
  end

  # A linha de separação do GFM: células só com hífens, com ou sem dois-pontos nas pontas.
  def separacao?(linha)
    celulas = linha.strip.delete_prefix('|').delete_suffix('|').split('|')
    celulas.any? && celulas.all? do |celula|
      tracos = celula.strip.delete_prefix(':').delete_suffix(':')
      tracos.present? && tracos.delete('-').empty?
    end
  end
end
