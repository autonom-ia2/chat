# A instrução da voz no GPT-Live, montada por orçamento (#3727, PR 1 da arquitetura da instrução de voz). Acima de
# 16.384 tokens o Live recusa a sessão ("Instructions must not exceed 16384 tokens"), e a ligação cairia para a
# Realtime. A instrução é contada pelo tokenizador do modelo (Agents::OrcamentoDeContexto, #3714) e, passando do teto,
# sai primeiro o que a voz menos precisa ter de cor, sempre em peças inteiras. As seções, da que mais importa à que
# menos importa:
# 1. o fixo da voz: o jeito de falar ao telefone (BLOCO), a delegação (DELEGAR), o sotaque, quem cuida do cliente, o
#    que vale na ligação sobre a instrução mantida (MANTIDA) e o AVISO. Nunca sai;
# 2. a instrução: a do agente (o `voz.md` curado, quando há, ou a do WhatsApp) e os outros blocos da base. Só sai como
#    último recurso, do fim do maior bloco, em fronteira de parágrafo (ou de linha, num parágrafo longo como uma
#    tabela): nunca no meio de uma regra;
# 3. a memória do cliente: a do CRM (#3713) e as ligações e notas da conversa. Fica à frente das mensagens até
#    TETO_DA_MEMORIA; sai peça inteira, na ordem de Voz::Instrucao.memoria (o que veio antes desta conversa primeiro);
# 4. as mensagens escritas antes da ligação: o que sobrar. Sai mensagem inteira, da mais antiga.
# A retomada (#3759: a cotação em andamento e a frase que retoma, Voz::Retomada) conta como memória no registro, mas não
# entra no teto da memória nem no corte das peças: sai só depois das mensagens e da memória, antes de a instrução
# encolher. Nunca é ela que sai primeiro.
# A base de conhecimento não entra: a voz pede ao backend (consultar_base). Tudo o que sai continua com o backend, que
# recebe a instrução e a conversa inteiras, e a voz é avisada (AVISO) de que deve delegar o fato que não estiver com
# ela, em vez de responder de cabeça.
#
# O teto: medido no Live em 11/12/2026 (#3714), 16.384 tokens passam e 16.385 são recusados, em prosa e em tabela. A
# MARGEM cobre um ajuste do lado da OpenAI no que ela conta. A RESERVA vem do desenho aprovado (folga para o que a
# ligação acrescenta); não foi medido se os acréscimos (`orientar`, `contexto`) contam no teto das instruções.
module Autonomia::Agents::Voz::Orcamento
  LIMITE = 16_384
  MARGEM = 64
  RESERVA = 1_000
  TETO = LIMITE - MARGEM - RESERVA
  TETO_DA_MEMORIA = 2_000
  # Um parágrafo mais longo que isto (tabela, lista comprida) é cortado na linha, para não levar junto mais que o preciso.
  PARAGRAFO_LONGO = 2_000
  OMISSAO = '[...]'.freeze
  SECOES = %w[instrucao memoria mensagens].freeze
  AVISO = <<~AVISO.strip
    # Parte das instruções está só com o seu backend
    Para caber na ligação, parte das instruções da empresa ou da conversa até aqui não está nestas instruções, mas o seu backend tem tudo. Fato, regra, preço ou combinado que não estiver aqui: delegue ao backend, nunca responda de cabeça.
  AVISO

  module_function

  def tokens(texto)
    Autonomia::Agents::OrcamentoDeContexto.tokens(texto)
  end

  # `folga`: os tokens do que ainda vai entrar na instrução e não está em `texto` (Voz::Instrucao.cabe?).
  def cabe?(texto, folga: 0)
    Autonomia::Agents::OrcamentoDeContexto.cabe?(texto, TETO - folga)
  end

  # `partes`: as de Voz::Instrucao.partes (não são alteradas). O bloco monta a instrução da voz com as partes que
  # ficaram. Devolve [a instrução, o registro]: o de `registro`, sem conteúdo. Sem nada mais para tirar, a instrução pode
  # sair acima do teto (`cabe` falso), e o Live a recusa (cai para a Realtime).
  def caber(partes)
    partes = partes.merge(base: partes[:base].dup, mensagens: partes[:mensagens].dup, memoria: Array(partes[:memoria]).dup)
    antes = por_secao(partes)
    instrucao = yield(partes)
    total = tokens(instrucao)
    while total > TETO && cortar!(partes, total - TETO)
      instrucao = yield(partes)
      total = tokens(instrucao)
    end
    [instrucao, registro(partes, antes, total)]
  end

  # Os tokens de cada seção e o total da instrução, o que saiu de cada seção (em tokens) e de onde veio a instrução
  # do agente. `cabe`: dentro do orçamento (com a reserva); `cabe_no_live`: dentro do teto que o Live aceita. Para o meta
  # da call (Waha::Ligacoes::Ia::Ligacao::INSTRUCAO_DA_VOZ) e o log: nunca leva texto.
  def registro(partes, antes, total)
    depois = por_secao(partes)
    { 'origem' => partes[:voz] ? 'curada' : 'crua', 'cabe' => total <= TETO, 'cabe_no_live' => total <= LIMITE,
      'tokens' => depois.merge('fixo' => total - depois.values.sum, 'reserva' => RESERVA, 'total' => total),
      'cortes' => SECOES.index_with { |secao| antes[secao] - depois[secao] } }
  end

  def por_secao(partes)
    { 'instrucao' => tokens(partes[:base].join("\n\n")), 'memoria' => tokens([*partes[:memoria], partes[:retomada]].compact.join("\n\n")),
      'mensagens' => tokens(partes[:mensagens].join("\n")) }
  end

  # Tira uma peça, na ordem do orçamento. Falso quando não sobra o que tirar.
  def cortar!(partes, excesso)
    excesso += tokens(AVISO) + 2 unless partes[:aviso]
    partes[:aviso] = AVISO
    pecas = partes[:mensagens].empty? || memoria_acima_do_teto?(partes) ? partes[:memoria] : partes[:mensagens]
    return pecas.shift if pecas.any?
    return partes.delete(:retomada) if partes[:retomada]

    encurtar_a_instrucao!(partes[:base], excesso)
  end

  def memoria_acima_do_teto?(partes)
    partes[:memoria].any? && tokens(partes[:memoria].join("\n\n")) > TETO_DA_MEMORIA
  end

  # O maior bloco da base perde o fim, em fronteira de parágrafo ou de linha, o bastante para o excesso (convertido em
  # caracteres pelo jeito do próprio bloco: prosa tem mais caracteres por token que tabela). Fica a marca do corte.
  def encurtar_a_instrucao!(base, excesso)
    maior = base.each_index.max_by { |i| base[i].bytesize }
    return false if maior.nil? || base[maior].bytesize <= OMISSAO.bytesize

    bloco = base[maior]
    base[maior] = encurtado(bloco, bloco.length - em_caracteres(excesso, bloco))
  end

  def encurtado(bloco, ate)
    loop do
      corte = fronteira(bloco, ate)
      novo = corte.positive? ? "#{bloco[0...corte].rstrip}\n#{OMISSAO}" : OMISSAO
      return novo if novo.bytesize < bloco.bytesize || corte.zero?

      ate = corte - 1
    end
  end

  # Onde cortar: o fim do último parágrafo que cabe e, se ele for longo, o fim da última linha. 0 é o bloco todo.
  def fronteira(bloco, ate)
    return 0 unless ate.positive?

    paragrafo = bloco.rindex("\n\n", ate)
    return paragrafo if paragrafo && ate - paragrafo <= PARAGRAFO_LONGO

    bloco.rindex("\n", ate) || 0
  end

  def em_caracteres(excesso, bloco)
    (excesso * bloco.length.fdiv([tokens(bloco), 1].max)).ceil
  end
end
