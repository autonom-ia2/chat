# A fila das importações (#3326), conferida a cada minuto: uma por vez na instalação inteira, para não disputar banco nem motor
# com o atendimento. Duas filas juntas (atraso, troca de versão): o índice único impede duas importações ao mesmo tempo, e a trava
# da linha, começar a mesma duas vezes.
class Waha::Trazidas::Fila
  # Sem uma mensagem nem o fim por esse tempo, o conector parou (motor reiniciado, por exemplo). Fica para a pessoa continuar.
  SILENCIO = 30.minutes
  # Arrumar as conversas parou de andar: o processo caiu no meio. Pode rodar de novo.
  ARRUMANDO = 15.minutes
  # Arrumar não deu certo nem repetindo quatro vezes: desiste, para não prender a fila das outras caixas. A pessoa vê que falhou e pode
  # continuar. O "antes" das conversas já arrumadas fica guardado.
  DESISTIR = 1.hour

  def perform
    destravar
    return if Waha::Trazida.trazendo.exists?

    proxima = Waha::Trazida.fila.where(comecar_em: ..Time.current).order(:comecar_em, :id).find { |trazida| pode_comecar?(trazida) }
    comecar(proxima) if proxima
  end

  private

  def destravar
    Waha::Trazida.trazendo.find_each do |trazida|
      if trazida.arrumando?
        arrumar_de_novo(trazida)
      elsif trazida.ultimo_sinal_em < SILENCIO.ago
        trazida.encerrar!('parou', erro: 'sem_sinal')
      end
    end
  end

  def arrumar_de_novo(trazida)
    return desistir(trazida) if trazida.terminou_em < DESISTIR.ago
    return if trazida.ultimo_sinal_em > ARRUMANDO.ago

    trazida.update!(ultimo_sinal_em: Time.current)
    Waha::Trazidas::ArrumarJob.perform_later(trazida.id)
  end

  def desistir(trazida)
    desistiu = trazida.with_lock { trazida.arrumando? && trazida.update!(situacao: :falhou, erro: 'nao_arrumou') }
    return unless desistiu

    Rails.logger.error("[waha][trazida] não arrumou trazida=#{trazida.id} inbox=#{trazida.inbox_id}")
    Waha::Trazidas::AvisarTelas.new(trazida).perform
  end

  # A caixa caiu de novo enquanto esperava: fica na fila até voltar, sem segurar as outras.
  def pode_comecar?(trazida)
    Waha::Trazidas::Oferta.new(trazida.inbox).disponivel?
  end

  def comecar(trazida)
    agora = Time.current
    comecou = trazida.with_lock(requires_new: true) do
      trazida.fila? && trazida.update!(situacao: :trazendo, comecou_em: agora, ultimo_sinal_em: agora)
    end
    entregar(trazida) if comecou
  rescue ActiveRecord::RecordNotUnique
    Rails.logger.info("[waha][trazida] outra começou antes trazida=#{trazida.id}")
  end

  # O conector não recebeu o pedido: a pessoa vê que não deu e tenta de novo. Se recebeu e só a resposta se perdeu, o painel
  # recusa a primeira mensagem, e ele para.
  def entregar(trazida)
    Waha::Trazidas::Entrega.new(trazida).ler!
    Rails.logger.info("[waha][trazida] começou trazida=#{trazida.id} inbox=#{trazida.inbox_id}")
  rescue SafeFetch::Error => e
    Rails.logger.error("[waha][trazida] pedido não entregue trazida=#{trazida.id} inbox=#{trazida.inbox_id} #{e.class}")
    trazida.encerrar!('falhou', erro: 'pedido_nao_entregue')
  end
end
