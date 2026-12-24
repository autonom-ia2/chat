# As falas da ligação, gravadas no registro dela enquanto ela corre (`falas_ao_vivo`). Fora da Ligacao só pelo tamanho.
module Waha::Ligacoes::Ia::Ligacao::FalasAoVivo
  FALAS = 'falas_ao_vivo'.freeze
  AUDIO_PERDIDO_ATE = 'audio_perdido_ate'.freeze
  AUDIO_CAIDO = 'audio_caido'.freeze
  # Só a queda no meio da ligação, sem a de quem desligou: até quando o cliente deixou de ouvir a agente (#4147).
  SEM_OUVIR_ATE = 'sem_ouvir_ate'.freeze

  # O que o cliente e a agente disseram, para o cartão "ao vivo" da ligação (contrato §5). Não vira nota na conversa. Da fala da
  # agente, `inicio` traz o id dela (`fala`), quando ela começou a sair do modelo (`comecou`, segundos desde 1970), se foi dita
  # enquanto ela esperava o sistema (`espera`) e se o cliente a cortou (`cortada`): a pergunta que a emissão pede é a que começou
  # depois da recusa, fora da espera, e foi ouvida inteira (#3988).
  def fala(lado, texto, segundos, inicio = {})
    texto = texto.to_s.squish
    return if texto.empty?

    @call.with_lock do
      falas = Array(@call.meta.to_h[FALAS]) + [{ 'lado' => lado, 'texto' => texto, 't' => segundos, **inicio.to_h.stringify_keys }]
      @call.update!(meta: (@call.meta || {}).merge(FALAS => falas))
    end
    @call.broadcast_voice_call_event('fala', streams: Crm::Access::CallStreams.do_conteudo(@call.conversation),
                                             lado: lado, texto: texto, t: segundos)
  end

  # Enquanto o áudio do motor voltava (Ponte#voltar_ao_motor), o que a agente dizia se perdeu: a fala que começou antes disso não vale
  # como a pergunta da emissão (#3988).
  # Enquanto ele volta (`audio_caiu`), nenhuma pergunta vale.
  def audio_caiu
    @call.with_lock { @call.update!(meta: @call.meta.to_h.merge(AUDIO_CAIDO => true)) }
  end

  def audio_perdido_ate(momento, desligou: false)
    marcas = { AUDIO_PERDIDO_ATE => momento, SEM_OUVIR_ATE => (momento unless desligou) }.compact
    @call.with_lock { @call.update!(meta: @call.meta.to_h.except(AUDIO_CAIDO).merge(marcas)) }
  end

  # A fala da agente que o cliente cortou depois de transcrita (EventosDaVoz#marcar_cortadas): não vale como a pergunta da emissão.
  def fala_cortada(id)
    @call.with_lock do
      falas = Array(@call.meta.to_h[FALAS])
      indice = falas.rindex { |fala| fala['fala'] == id }
      next unless indice

      falas[indice] = falas[indice].merge('cortada' => true)
      @call.update!(meta: @call.meta.merge(FALAS => falas))
    end
  end
end
