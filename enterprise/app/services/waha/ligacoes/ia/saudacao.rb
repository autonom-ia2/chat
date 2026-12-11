# A saudação da agente de IA na ligação (#3530, contrato v1 §2): enquanto a ligação ainda toca, a Ponte pede a fala de
# abertura ao motor de voz e guarda o áudio para tocar assim que atender. Chave inválida ou sem crédito aparece aqui,
# antes de atender, e a ligação segue tocando para a equipe. Quando a saudação acaba de tocar, o motor de voz fica
# sabendo (`saudou`, #3659): o que toca uma saudação gravada (o GPT-Live) só passa a ouvir o cliente depois dela.
module Waha::Ligacoes::Ia::Saudacao
  PRAZO_DA_SAUDACAO = 15

  private

  # O áudio da saudação, já em 16 kHz, ou nil se o motor de voz recusou (chave, crédito) ou não respondeu a tempo.
  def gerar_saudacao
    texto = fora_do_laco { @ligacao.saudacao }
    Async::Task.current.with_timeout(PRAZO_DA_SAUDACAO) { saudacao_da_voz(texto) }
  rescue Async::TimeoutError
    Rails.logger.warn("[voz] saudação não chegou a tempo call=#{@call_id}")
    nil
  end

  # O bloco é para o motor de voz que toca uma saudação já gravada (o GPT-Live): busca o clipe, fora do laço.
  def saudacao_da_voz(texto)
    saudacao = @voz.saudar(texto) { fora_do_laco { @ligacao.saudacao_gravada(texto) } }
    @fala_da_saudacao = saudacao[:fala]
    custo(*saudacao[:custo]) if saudacao[:custo]
    return recusou_a_saudacao(saudacao[:recusa]) if saudacao[:recusa]
    return if saudacao[:audio].nil?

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
    fora_do_laco { @ligacao.nao_pode_atender(recusa[:motivo]) } if recusa[:motivo]
    nil
  end
end
