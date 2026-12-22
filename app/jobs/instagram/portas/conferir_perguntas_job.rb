# Uma vez por dia (#4012): vê se as perguntas prontas que publicamos continuam no Instagram e retoma as que não entraram.
# Não desfaz nada: se trocaram por fora, a tela do canal conta e o dono escolhe. Só as contas com a flag ligada.
class Instagram::Portas::ConferirPerguntasJob < ApplicationJob
  queue_as :scheduled_jobs

  ESTADOS = %w[publicada publicando falhou].freeze
  # A Meta limita as chamadas: uma caixa de cada vez, com um respiro.
  INTERVALO = 2.seconds

  def perform(porta_id = nil)
    return conferir(porta_id) if porta_id

    portas.each_with_index { |id, indice| self.class.set(wait: indice * INTERVALO).perform_later(id) }
  end

  private

  def portas
    Instagram::Porta.where(tipo: Instagram::Portas::Perguntas::TIPO, estado: ESTADOS).includes(:account).order(:id)
                    .select { |porta| Instagram::Portas::Perguntas.ligada?(porta.account) }.map(&:id)
  end

  def conferir(porta_id)
    porta = Instagram::Porta.find_by(id: porta_id)
    Instagram::Portas::Perguntas.new(porta.inbox).conferir! if porta && Instagram::Portas::Perguntas.ligada?(porta.account)
  end
end
