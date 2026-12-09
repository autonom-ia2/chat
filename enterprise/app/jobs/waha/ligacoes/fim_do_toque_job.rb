# Fecha a ligação da caixa WAHA que ficou tocando no painel (#3502). O motor desiste do toque em 3 min e avisa o fim;
# se esse aviso se perdeu, nada mais tiraria o "tocando" do registro, e o atendente seguiria contado como ocupado.
# Roda a cada minuto (config/schedule.yml). Na mesma volta, encerra a ligação da agente de IA que ficou sem a ponte de
# voz (#3606 V8, Ia::SemPonte). O Voice::RingingTimeoutJob do upstream não serve aqui: ele trata só
# Meta e Twilio, e o cron dele está fora deste fork.
# A ligação feita pelo atendente (#3509) que ficou "chamando" pergunta antes ao motor: o cliente pode ter atendido e o
# aviso se perdido, e essa não pode virar "não atendeu". O motor diz como está (em curso, encerrada) e o registro segue
# por ele; o motor que não a conhece mais, ou que não responde por muito tempo, fecha como não atendida, para o
# atendente não ficar preso (uma ligação por atendente). A linha da conversa recebe o fim.
class Waha::Ligacoes::FimDoToqueJob < ApplicationJob
  queue_as :scheduled_jobs

  # O toque do motor (3 min) e uma folga para o aviso dele chegar primeiro.
  LIMITE = 3.minutes + 30.seconds
  # A ligação feita que o motor não confirma (fora do ar, ou ainda "chamando") fecha depois disto.
  SEM_O_MOTOR = 15.minutes

  def perform
    Call.waha.where(status: 'ringing').where('calls.created_at < ?', LIMITE.ago).find_each do |call|
      call.outgoing? ? conferir_a_feita(call) : fechar(call)
    end
    Waha::Ligacoes::Ia::SemPonte.varrer
  end

  private

  def conferir_a_feita(call)
    estado = Waha::Ligacoes::Motor.new(call.inbox).ligacao(call.provider_call_id)
    return fechar(call) if estado.nil? || (estado['status'] == 'ringing' && antiga?(call))

    evento = estado.merge('id' => call.provider_call_id, 'direction' => 'outgoing')
    Waha::Ligacoes::Status.new(inbox: call.inbox, evento: evento).perform
    # O aviso não mudou nada (a flag da conta saiu, por exemplo): a antiga ainda fecha.
    fechar(call.reload) if antiga?(call)
  rescue Waha::Client::Error => e
    Rails.logger.warn("[waha calls] conferir a ligação feita #{call.id} no motor: #{e.class}")
    fechar(call) if antiga?(call)
  end

  def antiga?(call)
    call.created_at < SEM_O_MOTOR.ago
  end

  def fechar(call)
    fechada = call.with_lock do
      next false unless call.ringing?
      # Alguém está atendendo agora: o motor responde (ou a reserva vence) antes da próxima rodada.
      next false if call.meta.to_h.dig(Waha::Ligacoes::Atendimento::RESERVA, 'ate').to_i > Time.zone.now.to_i

      Waha::Ligacoes::Fim.encerrar!(call, 'no_answer', end_reason: Waha::Ligacoes::Fim::TOQUE_ESGOTADO)
      true
    end
    Waha::Ligacoes::LinhaDeSaida.terminou!(call) if fechada && call.outgoing?
  end
end
