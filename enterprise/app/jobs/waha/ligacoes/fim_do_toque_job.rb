# Fecha a ligação da caixa WAHA que ficou tocando no painel (#3502). O motor desiste do toque em 3 min e avisa o fim;
# se esse aviso se perdeu, nada mais tiraria o "tocando" do registro, e o atendente seguiria contado como ocupado.
# Roda a cada minuto (config/schedule.yml). O Voice::RingingTimeoutJob do upstream não serve aqui: ele trata só
# Meta e Twilio, e o cron dele está fora deste fork.
# A ligação feita pelo atendente (#3509) que ficou "chamando" também fecha: o motor desiste da oferta em 60 s, e sem o
# aviso dela o atendente não conseguiria ligar de novo (uma ligação por atendente). A linha da conversa recebe o fim.
class Waha::Ligacoes::FimDoToqueJob < ApplicationJob
  queue_as :scheduled_jobs

  # O toque do motor (3 min) e uma folga para o aviso dele chegar primeiro.
  LIMITE = 3.minutes + 30.seconds

  def perform
    Call.waha.where(status: 'ringing').where('calls.created_at < ?', LIMITE.ago).find_each do |call|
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
end
