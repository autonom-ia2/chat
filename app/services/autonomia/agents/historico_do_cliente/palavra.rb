# A BUSCA POR PALAVRA da memória sob demanda (#3824): o corte quando o histórico não cabe no leitor e a queda quando o
# leitor não responde a tempo. Medida em 12/12 com conversa real: acerta de 42% a 58% sozinha, por isso não é o caminho
# principal.
#
# O Postgres faz tudo (dicionário português, com radical: "preço" acha "preços"): os textos já montados vão como um
# vetor numa consulta só, e volta a ordem dos que têm alguma das palavras, do mais relevante ao menos; no empate, o
# mais novo. As palavras são as que o modelo do agente escreveu na pergunta, ligadas por "ou"; nada aqui interpreta a
# frase. O aspas e o hífen do começo, que no `websearch_to_tsquery` mudam o sentido (frase exata, "sem esta palavra"),
# saem de cada palavra.
module Autonomia::Agents::HistoricoDoCliente::Palavra
  CONSULTA = <<~SQL.squish.freeze
    SELECT t.n - 1 FROM unnest(ARRAY[?]::text[]) WITH ORDINALITY AS t(texto, n), websearch_to_tsquery('portuguese', ?) AS q
    WHERE to_tsvector('portuguese', t.texto) @@ q
    ORDER BY ts_rank(to_tsvector('portuguese', t.texto), q) DESC, t.n DESC
  SQL

  module_function

  # As posições (0 em diante) dos textos com alguma palavra da pergunta, do mais relevante ao menos.
  def ranquear(textos, pergunta)
    termos = pergunta.to_s.split.map { |palavra| palavra.delete('"').delete_prefix('-') }.compact_blank
    return [] if textos.empty? || termos.empty?

    sql = ActiveRecord::Base.sanitize_sql_array([CONSULTA, textos, termos.join(' or ')])
    sem_log { ActiveRecord::Base.connection.select_values(sql).map(&:to_i) }
  end

  # O SQL leva a pergunta e o texto do cliente: com o log em debug, não vai ao log (LGPD, como o rastro).
  def sem_log(&)
    logger = ActiveRecord::Base.logger
    logger.respond_to?(:silence) ? logger.silence(&) : yield
  end
end
