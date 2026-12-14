# O batimento da porta oficial (#3759, item 1): pergunta à porta como ela está e guarda a resposta
# (Whatsapp::Ligacoes::SaudeDaPorta). Sem a porta na instalação, nada a perguntar.
class Whatsapp::Ligacoes::SaudeDaPortaJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    return unless Whatsapp::Ligacoes::PortaOficial.configurada?

    Whatsapp::Ligacoes::SaudeDaPorta.bateu!(motivo)
  end

  private

  # nil quando a porta está bem; senão, o motivo curto que vai para o log. Os recursos que ela anuncia ("listen", #3890)
  # ficam guardados a cada resposta.
  def motivo
    corpo = Whatsapp::Ligacoes::PortaOficial.new(nil).saude
    Whatsapp::Ligacoes::SaudeDaPorta.guardar_recursos!(corpo.to_h['recursos'])
    return 'parando' if corpo.to_h['parando'] == true

    'nao_ok' unless corpo.to_h['ok'] == true
  rescue Waha::Client::Error => e
    e.status.present? ? "http_#{e.status}" : e.class.name.demodulize.underscore
  end
end
