# A fila das importações (#3326), conferida a cada minuto: uma por vez na instalação inteira, para não disputar banco nem motor
# com o atendimento. O índice único do banco garante isso também na troca de versão, com dois crons no ar.
class Waha::Trazidas::Fila
  # Sem uma mensagem nem o fim por esse tempo, o conector parou (motor reiniciado, por exemplo). Fica para a pessoa continuar.
  SILENCIO = 30.minutes
  # Arrumar as conversas não terminou: o processo caiu no meio. Pode rodar de novo.
  ARRUMANDO = 15.minutes

  def perform
    destravar
    return if Waha::Trazida.trazendo.exists?

    proxima = Waha::Trazida.fila.where(comecar_em: ..Time.current).order(:comecar_em, :id).find { |trazida| pode_comecar?(trazida) }
    comecar(proxima) if proxima
  end

  private

  def destravar
    Waha::Trazida.trazendo.find_each do |trazida|
      if trazida.desfecho
        Waha::Trazidas::ArrumarJob.perform_later(trazida.id) if trazida.terminou_em < ARRUMANDO.ago
      elsif trazida.ultimo_sinal_em < SILENCIO.ago
        trazida.encerrar!('parou', erro: 'sem_sinal')
      end
    end
  end

  # A caixa caiu de novo enquanto esperava: fica na fila até voltar, sem segurar as outras.
  def pode_comecar?(trazida)
    Waha::Trazidas::Oferta.new(trazida.inbox).disponivel?
  end

  def comecar(trazida)
    agora = Time.current
    Waha::Trazida.transaction(requires_new: true) do
      trazida.update!(situacao: :trazendo, comecou_em: trazida.comecou_em || agora, ultimo_sinal_em: agora)
    end
    entregar(trazida)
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
