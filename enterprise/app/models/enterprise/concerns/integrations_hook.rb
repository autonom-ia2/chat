module Enterprise::Concerns::IntegrationsHook
  extend ActiveSupport::Concern

  included do
    before_destroy :clear_monitor_slack_channels, if: :slack?
    # #3508: a chave da OpenAI da conta colada, trocada ou religada refaz o resumo das ligações dos últimos 7 dias.
    after_commit :resumir_as_ligacoes, on: %i[create update], if: :chave_da_ia_mudou?
  end

  # #3508: o aviso no sino sobre a chave da OpenAI tem o hook como ator; a lista de avisos lê isto dele.
  def push_event_data
    { id: id, app_id: app_id }
  end

  private

  def chave_da_ia_mudou?
    crm_kanban_ai? && enabled? && (previously_new_record? || saved_change_to_settings? || saved_change_to_status?)
  end

  def resumir_as_ligacoes
    Waha::Ligacoes::ResumosParadosJob.perform_later(account_id)
  end

  # A saved channel belongs to the disconnected workspace, so it must not carry over to the next connection.
  def clear_monitor_slack_channels
    ConversationMonitors::Monitor.where(account_id: account_id).update_all(slack_channel_id: nil) # rubocop:disable Rails/SkipsModelValidations
  end
end
