# Campaign mark on reply (#1002, PRD D14 and §8.3). Registered on AsyncDispatcher by
# config/initializers/campaign_journey.rb (AsyncDispatcher is not edited). Off with the journey
# (CAMPAIGN_JOURNEY_ENABLED). #3637: a linha da ligação que o cliente fez também é resposta (CampaignJourney::LigacaoRecebida).
class CampaignJourney::ReplyMarkListener < BaseListener
  def message_created(event)
    message, = extract_message_and_account(event)
    return unless CampaignJourney::LigacaoRecebida.resposta?(message)
    return unless CampaignJourney::Config.enabled?

    CampaignJourney::ReplyMarkJob.perform_later(message.id)
  end

  # #3637: a linha da ligação nasce tocando, antes do registro dela, e por isso ainda não conta no message_created. Conta
  # quando o painel cria o registro (o evento da ligação recebida, Call::Eventos) ou quando a linha passa a atendida
  # (atendida no celular, numa caixa sem o painel). A marca não se repete (CampaignJourney::CampaignMarks.mark!).
  def ligacao_recebida(event)
    linha = event.data[:call]&.message
    return unless linha && CampaignJourney::LigacaoRecebida.conta?(linha)

    marcar_a_ligacao(linha)
  end

  def message_updated(event)
    message, = extract_message_and_account(event)
    return unless event.data[:previous_changes].to_h.key?('content_attributes')
    return unless CampaignJourney::LigacaoRecebida.linha?(message) && CampaignJourney::LigacaoRecebida.atendida?(message)

    marcar_a_ligacao(message)
  end

  private

  def marcar_a_ligacao(linha)
    return unless CampaignJourney::Config.enabled?

    CampaignJourney::ReplyMarkJob.perform_later(linha.id)
  end
end
