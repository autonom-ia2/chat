# A recusa do canal depois da pergunta dos supostos da garantia (#3989) fica no marco da pergunta, porque o reenvio pelo painel a apaga
# da mensagem. Só confere a mudança e grava (SimDoCliente.recusa_do_canal); a mensagem e o que sai para o canal não mudam. No despacho
# síncrono: gravada na hora da recusa, antes de o reenvio poder apagá-la e antes da conferência seguinte da emissão. Erro aqui não
# sobe para quem gravou a recusa na mensagem.
class Autonomia::RecusaNaGarantiaListener < BaseListener
  FALHOU = 'failed'.freeze

  def message_created(event)
    mensagem = event.data[:message]
    recusa(mensagem) if mensagem&.failed?
  end

  def message_updated(event)
    status = event.data[:previous_changes].to_h.with_indifferent_access[:status]
    recusa(event.data[:message]) if status.present? && status.last.to_s == FALHOU
  end

  private

  def recusa(mensagem)
    Autonomia::Agents::Tools::Native::SeguroGarantia::SimDoCliente.recusa_do_canal(mensagem) if mensagem
  rescue StandardError => e
    Rails.logger.error("[RecusaNaGarantia] não gravou a recusa mensagem=#{mensagem&.id} #{e.class}")
  end
end
