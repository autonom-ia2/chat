# A campanha de e-mail pronta: mandar agora, agendar, retomar, cancelar ou apagar. O corpo é uma página inteira, então a
# pessoa confere pelo assunto.
class Autonomia::Guide::CartaoDaCampanha::DoEmail < Autonomia::Guide::CartaoDaCampanha::Leitura
  def existe? = campanha.present?
  def nome = campanha.name
  def assunto = campanha.subject
  def contados = @valores.keys & %w[scheduled_at]
  def para_quem = texto('faltam_pessoas', count: campanha.email_campaign_recipients.pending.count)

  def canal
    remetente = campanha.sender_address
    remetente ? "#{texto('canais.email')} (#{remetente})" : texto('canais.email')
  end

  # Agendar sem hora a plataforma recusa: a linha não aparece.
  def quando
    return agora unless @acao.end_with?('/schedule')

    hora = @valores['scheduled_at'].presence && Time.zone.parse(@valores['scheduled_at'].to_s)
    quando_sai(hora) if hora
  rescue ArgumentError
    nil
  end

  private

  def campanha = (@campanha ||= ::EmailCampaign.find_by(account_id: @account.id, id: @id))
end
