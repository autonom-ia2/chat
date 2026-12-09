# A saudação da agente de IA na ligação (#3530, contrato v1 §2): enquanto a ligação ainda toca, a Ponte pede a fala de
# abertura à OpenAI Realtime e guarda o áudio para tocar assim que atender. Chave inválida ou sem crédito aparece aqui,
# antes de atender, e a ligação segue tocando para a equipe.
module Waha::Ligacoes::Ia::SaudacaoDaRealtime
  PRAZO_DA_SAUDACAO = 15

  private

  # O áudio da saudação, já em 16 kHz, ou nil se a OpenAI recusou (chave, crédito) ou não respondeu a tempo.
  def gerar_saudacao
    audio = ''.b
    Async::Task.current.with_timeout(PRAZO_DA_SAUDACAO) do
      while (evento = @openai.ler)
        fim = passo_da_saudacao(evento, audio) if evento.is_a?(Hash)
        return fim[:audio] if fim
      end
    end
    nil
  rescue Async::TimeoutError
    Rails.logger.warn("[voz] saudação não chegou a tempo call=#{@call_id}")
    nil
  end

  # { audio: } quando a saudação terminou (audio nil se a OpenAI recusou); nil enquanto ela chega.
  def passo_da_saudacao(evento, audio)
    case evento['type']
    when 'error' then { audio: recusou_a_saudacao(evento) }
    when 'response.done' then { audio: saudacao_pronta(audio, evento['response']) }
    when 'response.output_audio.delta'
      audio << Base64.decode64(evento['delta'].to_s)
      nil
    when 'response.output_audio_transcript.done'
      @fala_da_saudacao = evento['transcript']
      nil
    end
  end

  def saudacao_pronta(audio, resposta)
    custo(Autonomia::Agents::Voz::Sessao.modelo, resposta.to_h['usage'])
    return recusou_a_saudacao(resposta.to_h['status_details'].to_h) if resposta.to_h['status'] == 'failed'
    return if resposta.to_h['status'] != 'completed'

    fora_do_laco { @ligacao.saudacao_deu_certo }
    inteiros = audio.bytesize - (audio.bytesize % Waha::Ligacoes::Ia::Audio::BLOCO_DA_DESCIDA)
    Waha::Ligacoes::Ia::Audio.descer(audio.byteslice(0, inteiros))
  end

  # `evento`: o evento `error` da Realtime, ou o `status_details` do response.done que falhou; os dois trazem `error`.
  def recusou_a_saudacao(evento)
    Rails.logger.warn("[voz] OpenAI recusou a saudação call=#{@call_id} code=#{evento.dig('error', 'code')}")
    motivo = Autonomia::Agents::Voz::Parada.motivo_do_erro(evento['error'])
    fora_do_laco { @ligacao.nao_pode_atender(motivo) } if motivo
    nil
  end
end
