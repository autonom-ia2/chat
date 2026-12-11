# A instrução da voz no GPT-Live tem teto (#3673): acima de 16.384 tokens o Live recusa a sessão ("Instructions must not
# exceed 16384 tokens", `invalid_value`), e a ligação tocaria para a equipe. Aqui a instrução é medida antes de abrir a
# sessão e, passando do teto, sai primeiro o que a voz menos precisa ter de cor:
# 1. as mensagens escritas antes da ligação, da mais antiga (até 20, ~12 KB no pior caso);
# 2. o resto da memória: a do CRM (~6 KB no pior caso, #3713), as ligações e as notas da conversa (~6 KB);
# 3. o maior bloco da base, do fim para o começo (a instrução do dono ou os documentos do modelo pronto: os únicos sem
#    teto, e os que passam do limite).
# O jeito de falar ao telefone, a delegação, o sotaque e quem cuida do cliente nunca saem: ficam fora da base. Tudo o
# que sai continua com o backend, que recebe a instrução inteira, e a voz é avisada (AVISO) de que deve delegar o fato
# que não estiver com ela, em vez de responder de cabeça.
#
# Sem o contador de tokens do modelo, a conta é pelo tamanho em bytes. Medido no próprio Live (11/12/2026): numa
# instrução de prosa em português, ~4,2 bytes por token (68.437 bytes passaram, 71.250 não). Número e tabela chegam a
# ~3 bytes por token, e a conta usa esse pior caso: a prosa começa a ser cortada perto de 11,7 mil tokens reais, mas a
# sessão nunca é recusada por tamanho.
module Autonomia::Agents::Voz::CabeNoLive
  LIMITE = 16_384
  BYTES_POR_TOKEN = 3
  TETO = LIMITE * BYTES_POR_TOKEN
  OMISSAO = ' [...]'.freeze
  AVISO = <<~AVISO.strip
    # Parte das instruções está só com o seu backend
    Para caber na ligação, parte das instruções da empresa ou da conversa até aqui não está nestas instruções, mas o seu backend tem tudo. Fato, regra, preço ou combinado que não estiver aqui: delegue ao backend, nunca responda de cabeça.
  AVISO

  module_function

  # `partes`: as de Voz::Instrucao.partes. O bloco monta a instrução da voz com as partes que ficaram. Devolve
  # [a instrução, o que saiu (:mensagem, :contexto, :bloco, um por corte)].
  def caber(partes)
    partes = partes.merge(base: partes[:base].dup, mensagens: partes[:mensagens].dup)
    cortes = []
    instrucao = yield(partes)
    while instrucao.bytesize > TETO && (corte = cortar!(partes, instrucao.bytesize - TETO))
      cortes << corte
      instrucao = yield(partes)
    end
    [instrucao, cortes]
  end

  def cortar!(partes, excesso)
    excesso += AVISO.bytesize + 2 unless partes[:aviso]
    partes[:aviso] = AVISO
    if partes[:mensagens].any?
      partes[:mensagens].shift
      :mensagem
    elsif partes[:contexto]
      partes[:contexto] = nil
      :contexto
    else
      cortar_o_maior!(partes[:base], excesso)
    end
  end

  # Do fim para o começo, só o que passa do teto (o bloco menor que isso fica só com a marca do corte, e o próximo
  # maior segue). nil quando não sobra o que cortar.
  def cortar_o_maior!(base, excesso)
    maior = base.each_index.max_by { |i| base[i].bytesize }
    return if maior.nil? || base[maior].bytesize <= OMISSAO.bytesize * 2

    base[maior] = base[maior].truncate_bytes([base[maior].bytesize - excesso, OMISSAO.bytesize].max, omission: OMISSAO)
    :bloco
  end
end
