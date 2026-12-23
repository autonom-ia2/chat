# Retomar uma campanha pausada: o `:id` é o da pausa, e a campanha é a dela.
class Autonomia::Guide::CartaoDaCampanha::DaPausa < Autonomia::Guide::CartaoDaCampanha::DaConta
  def quando = agora

  private

  def hora = nil

  def campanha
    @campanha ||= ::CampaignPause.find_by(account_id: @account.id, pausable_type: 'Campaign', id: @id)&.pausable
  end
end
