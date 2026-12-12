# A saudação da agente de IA na ligação (#3530, contrato v1 §2): enquanto a ligação ainda toca, a Ponte pede a fala de
# abertura ao motor de voz e guarda o áudio para tocar assim que atender. Chave inválida ou sem crédito aparece aqui,
# antes de atender, e a ligação segue tocando para a equipe. Quando a saudação acaba de tocar, o motor de voz fica
# sabendo (`saudou`, #3659): o que toca uma saudação gravada (o GPT-Live) só passa a ouvir o cliente depois dela.
module Waha::Ligacoes::Ia::Saudacao
  PRAZO_DA_SAUDACAO = 15

  private

  def saudar
    gerar_saudacao if abrir_sessao
  end

  # A sessão no motor de voz da ligação (Ponte#abrir_voz); nil quando o GPT-Live não abriu e a ligação cai para a Realtime.
  def abrir_sessao
    @voz = abrir_voz(@ligacao.chave)
    @voz&.configurar(**fora_do_laco { @ligacao.sessao })
    @voz
  end

  # O GPT-Live não abriu, recusou por um motivo que não é da conta ou não teve a saudação a tempo (#3673): a mesma
  # ligação, ainda tocando, sai pela Realtime, e o cliente é atendido. A sessão do Live é fechada (e cobrada). Crédito e
  # chave inválida não chegam aqui: a Realtime falharia igual. O agente que atende só no Live (#3642,
  # Ligacao#cair_para_a_realtime) não cai: nil, e a ligação segue tocando para a equipe.
  def saudar_pela_realtime
    return if @queda.nil?

    ultimos_eventos(@voz&.fechar)
    fora_do_laco { @ligacao.cair_para_a_realtime(@queda) }
    @queda = nil
    saudar unless @ligacao.live?
  end

  # O áudio da saudação, já em 16 kHz, ou nil se o motor de voz recusou (chave, crédito) ou não respondeu a tempo.
  def gerar_saudacao
    texto = fora_do_laco { @ligacao.saudacao }
    Async::Task.current.with_timeout(PRAZO_DA_SAUDACAO) { saudacao_da_voz(texto) }
  rescue Async::TimeoutError
    Rails.logger.warn("[voz] saudação não chegou a tempo call=#{@call_id}")
    cair_para_a_realtime('saudacao_demorou')
  end

  # O bloco é para o motor de voz que toca uma saudação já gravada (o GPT-Live): busca o clipe, fora do laço.
  def saudacao_da_voz(texto)
    saudacao = @voz.saudar(texto) { fora_do_laco { @ligacao.saudacao_gravada(texto) } }
    @fala_da_saudacao = saudacao[:fala]
    custo(*saudacao[:custo]) if saudacao[:custo]
    return recusou_a_saudacao(saudacao[:recusa]) if saudacao[:recusa]
    return cair_para_a_realtime('sem_clipe') if saudacao[:audio].nil?

    fora_do_laco { @ligacao.saudacao_deu_certo }
    saudacao[:audio]
  end

  # A saudação acabou de tocar para o cliente (ou ele a cortou).
  def saudacao_tocou
    @saudando = false
    para_a_voz { |voz| voz.saudou(@fala_da_saudacao) }
  end

  def recusou_a_saudacao(recusa)
    Rails.logger.warn("[voz] OpenAI recusou a saudação call=#{@call_id} code=#{recusa[:codigo]}")
    return cair_para_a_realtime(recusa[:codigo].presence || 'recusou') if recusa[:motivo].nil?

    fora_do_laco { @ligacao.nao_pode_atender(recusa[:motivo]) }
    nil
  end

  # O motor de voz não abriu (Ponte#abrir_voz), dentro do rescue: 401 é a chave da conta, e a ligação segue para a equipe
  # (a Realtime falharia igual); o resto, no GPT-Live, cai para a Realtime. Na Realtime, o erro sobe.
  def nao_abriu(motivo)
    fora_do_laco { @ligacao.nao_pode_atender(Autonomia::Agents::Voz::Parada::CHAVE_INVALIDA) } if motivo == 401
    raise if motivo == 401 || !@ligacao.live?

    cair_para_a_realtime("nao_abriu_#{motivo}")
  end

  # Só no GPT-Live (#3673): a Ponte tenta de novo pela Realtime (Ponte#saudar_pela_realtime). Na Realtime, nil.
  def cair_para_a_realtime(motivo)
    @queda = motivo.to_s if @ligacao.live?
    nil
  end
end
