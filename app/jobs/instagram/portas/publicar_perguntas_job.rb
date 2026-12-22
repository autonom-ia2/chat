# Põe as perguntas prontas no Instagram (#4012) e tenta de novo sozinho quando ele não responde. Depois da última espera,
# quem retoma é a conferência do dia ou a tela aberta de novo.
class Instagram::Portas::PublicarPerguntasJob < MutexApplicationJob
  queue_as :default
  # Duas publicações da mesma caixa ao mesmo tempo: a segunda espera, para a última escolha do dono ser a que fica.
  retry_on_lock_conflict wait: 10.seconds, attempts: 6

  ESPERAS = [1.minute, 5.minutes, 30.minutes, 2.hours, 6.hours].freeze

  # `vez`: a da publicação que começou esta série; nil na retomada, que tenta uma vez só.
  def perform(porta_id, tentativa: 0, vez: nil)
    porta = Instagram::Porta.find_by(id: porta_id)
    return if porta.nil? || !Instagram::Portas::Perguntas.ligada?(porta.account) || Instagram::Portas::Perguntas.passou_a_vez?(porta_id, vez)

    with_lock(Instagram::Portas::Perguntas.trava(porta_id), Instagram::Portas::Perguntas::TRAVA) do
      # A trava pode ter esperado outra publicação: vale o que está gravado agora.
      terminou = Instagram::Portas::Publicacao.new(porta.reload).call
      espera = ESPERAS[tentativa]
      self.class.set(wait: espera).perform_later(porta_id, **{ tentativa: tentativa + 1, vez: vez }.compact) unless terminou || espera.nil?
    end
  end
end
