# As gravações que esperam na porta oficial (#3759): pergunta a ela e manda guardar cada uma. Roda logo depois do fim da
# ligação da agente (depois_da_ligacao) e a cada 2 min, o que cobre a porta ou o painel fora do ar naquela
# hora: ela guarda até o painel confirmar. Sem a porta na instalação, não faz nada.
class Whatsapp::Ligacoes::GravacoesDaPortaJob < ApplicationJob
  queue_as :default

  # O tempo de a porta fechar o arquivo depois do fim da ligação.
  ESPERA = 5.seconds

  # A ligação acabou: se foi a agente que atendeu pela porta, a gravação dela já pode ser buscada.
  def self.depois_da_ligacao(call)
    return unless call.whatsapp? && call.recording_enabled? && Whatsapp::Ligacoes::PortaOficial.configurada?
    return if call.meta.to_h[Waha::Ligacoes::Ia::Atendimento::MARCA].blank?

    set(wait: ESPERA).perform_later
  end

  def perform
    return unless Whatsapp::Ligacoes::PortaOficial.configurada?

    Whatsapp::Ligacoes::PortaOficial.new(nil).gravacoes.each { |evento| guardar(evento) }
  rescue Waha::Client::Error => e
    Rails.logger.warn("[voz] gravações da porta: #{e.class} status=#{e.status}")
  end

  private

  def guardar(evento)
    call = Call.whatsapp.find_by(provider_call_id: evento['id'].to_s)
    return Whatsapp::Ligacoes::GravacaoDaPortaJob.perform_later(call.id, evento) if call

    Rails.logger.warn('[voz] gravação na porta de uma ligação que o painel não tem') if evento['overdue'] == true
  end
end
