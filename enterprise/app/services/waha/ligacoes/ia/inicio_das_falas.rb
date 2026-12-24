# Quando cada fala da agente começou, se ela esperava o sistema e se o cliente a cortou (#3988): a emissão da garantia só aceita
# como pergunta a fala que começou depois da recusa, fora da espera, e foi ouvida inteira. Parte da EventosDaVoz.
module Waha::Ligacoes::Ia::InicioDasFalas
  # As falas da agente com o começo guardado e a transcrição ainda por chegar.
  MAX_FALAS_ABERTAS = 20
  # Em segundos: a ligação que o motor dá por acabada até aqui, depois de o áudio fechar, acabou porque o cliente desligou. Passou disso,
  # ele ouviu silêncio antes de desligar.
  DESLIGOU_ATE = 3

  private

  # O primeiro pedaço de cada fala da agente, pelo id que o motor dá a ela: quando chegou, se a agente esperava o sistema e, se o
  # cliente falou por cima, que foi cortada. Sai quando a fala chega transcrita (`fala`); a que nunca chega não fica para sempre.
  def inicio_das_falas
    @inicio_das_falas ||= {}
  end

  def guardar_o_inicio(fala)
    return if inicio_das_falas.key?(fala)

    inicio_das_falas.shift if inicio_das_falas.size >= MAX_FALAS_ABERTAS
    inicio_das_falas[fala] = { fala: fala, comecou: Time.current.to_f.round(3), espera: esperando_o_sistema? || nil }.compact
  end

  # A fala cortada pelo cliente não foi ouvida inteira, e não vale como a pergunta da emissão (#3988): a que tocava e as da fila. A que
  # já tocou inteira não é marcada, mesmo com a transcrição ainda por chegar. Já transcrita, a marca vai para a fala gravada.
  def marcar_cortadas(da_fila)
    abertas, gravadas = da_fila.partition { |fala| inicio_das_falas.key?(fala) }
    abertas.each { |fala| inicio_das_falas[fala][:cortada] = true }
    fora_do_laco { gravadas.each { |fala| @ligacao.fala_cortada(fala) } } if gravadas.any?
  end

  # Enquanto o áudio do motor volta (Ponte#voltar_ao_motor), o que a agente diz se perde: nenhuma pergunta da emissão vale, e a marca
  # sai mesmo se a volta falhar. O áudio também fecha quando o cliente desliga: aí ele não perdeu nada (#4147).
  def sem_perguntas_ate_voltar
    caiu_em = relogio
    fora_do_laco { @ligacao.audio_caiu }
    volta = yield
  ensure
    desligou = volta == :encerrada && relogio - caiu_em <= DESLIGOU_ATE
    fora_do_laco { @ligacao.audio_perdido_ate(Time.current.to_f.round(3), desligou: desligou) }
  end

  # O Live soube depois de gravada que o cliente falava por cima do fim desta fala (FalasDoLive#cliente_por_cima).
  def cortou(fala)
    fora_do_laco { @ligacao.fala_cortada(fala) }
  end
end
