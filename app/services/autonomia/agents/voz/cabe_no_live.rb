# A instrução da voz no GPT-Live tem teto (#3673): acima de 16.384 tokens o Live recusa a sessão ("Instructions must not
# exceed 16384 tokens", `invalid_value`), e a ligação cairia para a Realtime. Aqui a instrução é contada antes de abrir a
# sessão e, passando do teto, sai primeiro o que a voz menos precisa ter de cor:
# 1. as mensagens escritas antes da ligação, da mais antiga (até 20, ~12 KB no pior caso);
# 2. o resto da memória: a do CRM (~6 KB no pior caso, #3713), as ligações e as notas da conversa (~6 KB);
# 3. o maior bloco da base, do fim para o começo (a instrução do dono ou os documentos do modelo pronto: os únicos sem
#    teto, e os que passam do limite).
# O jeito de falar ao telefone, a delegação, o sotaque e quem cuida do cliente nunca saem: ficam fora da base. Tudo o
# que sai continua com o backend, que recebe a instrução inteira, e a voz é avisada (AVISO) de que deve delegar o fato
# que não estiver com ela, em vez de responder de cabeça.
#
# A conta é a do próprio tokenizador do modelo (#3714, Agents::OrcamentoDeContexto). Medido no Live em 11/12/2026,
# com instruções sintéticas contadas por ele: 16.384 tokens passam e 16.385 são recusados, em prosa (69.746 bytes, 4,26
# bytes por token) e em tabela de números (30.640 bytes, 1,87 bytes por token). A estimativa anterior, de 3 bytes por
# token, cortava a prosa cedo demais e deixava passar a tabela grande, que o Live recusava.
module Autonomia::Agents::Voz::CabeNoLive
  LIMITE = 16_384
  # Folga pequena, para um ajuste do lado da OpenAI no que ela conta (a medida de 11/12 bateu token a token).
  MARGEM = 64
  TETO_EM_TOKENS = LIMITE - MARGEM
  OMISSAO = ' [...]'.freeze
  AVISO = <<~AVISO.strip
    # Parte das instruções está só com o seu backend
    Para caber na ligação, parte das instruções da empresa ou da conversa até aqui não está nestas instruções, mas o seu backend tem tudo. Fato, regra, preço ou combinado que não estiver aqui: delegue ao backend, nunca responda de cabeça.
  AVISO

  module_function

  def tokens(texto)
    Autonomia::Agents::OrcamentoDeContexto.tokens(texto)
  end

  # `folga`: os tokens do que ainda vai entrar na instrução e não está em `texto`.
  def cabe?(texto, folga: 0)
    Autonomia::Agents::OrcamentoDeContexto.cabe?(texto, TETO_EM_TOKENS - folga)
  end

  # `partes`: as de Voz::Instrucao.partes. O bloco monta a instrução da voz com as partes que ficaram. Devolve
  # [a instrução, o corte]: nil quando coube inteira; senão, sem conteúdo, quantos tokens havia e ficaram e quantos
  # bytes saíram de cada parte (para medir em produção, Waha::Ligacoes::Ia::Ligacao::CORTE_DO_LIVE). Sem nada mais para
  # tirar, a instrução pode sair acima do teto: o corte diz isso também, e o Live a recusa (cai para a Realtime).
  def caber(partes)
    partes = partes.merge(base: partes[:base].dup, mensagens: partes[:mensagens].dup)
    instrucao = yield(partes)
    antes = total = tokens(instrucao)
    saiu = Hash.new(0)
    while total > TETO_EM_TOKENS && (parte, bytes = cortar!(partes, total - TETO_EM_TOKENS))
      saiu[parte] += bytes
      instrucao = yield(partes)
      total = tokens(instrucao)
    end
    [instrucao, (corte(antes, total, saiu) if saiu.any? || total > TETO_EM_TOKENS)]
  end

  def corte(antes, total, saiu)
    { 'tokens_antes' => antes, 'tokens' => total, 'bytes_que_sairam' => saiu.transform_keys(&:to_s) }
  end

  # [a parte, quantos bytes saíram dela], ou nil quando não sobra o que cortar.
  def cortar!(partes, excesso)
    excesso += tokens(AVISO) + 1 unless partes[:aviso]
    partes[:aviso] = AVISO
    if partes[:mensagens].any?
      ['mensagens', partes[:mensagens].shift.bytesize]
    elsif partes[:contexto]
      ['contexto', partes.delete(:contexto).bytesize]
    else
      cortar_o_maior!(partes[:base], excesso)
    end
  end

  # Do fim para o começo, só o que passa do teto, convertido em bytes pelo jeito do próprio bloco (prosa tem mais bytes
  # por token que tabela). O bloco menor que isso fica só com a marca do corte, e o próximo maior segue.
  def cortar_o_maior!(base, excesso)
    maior = base.each_index.max_by { |i| base[i].bytesize }
    return if maior.nil? || base[maior].bytesize <= OMISSAO.bytesize * 2

    bloco = base[maior]
    base[maior] = bloco.truncate_bytes([bloco.bytesize - em_bytes(excesso, bloco), OMISSAO.bytesize].max, omission: OMISSAO)
    ['bloco', bloco.bytesize - base[maior].bytesize]
  end

  def em_bytes(tokens_a_tirar, bloco)
    (tokens_a_tirar * bloco.bytesize.fdiv([tokens(bloco), 1].max)).ceil
  end
end
