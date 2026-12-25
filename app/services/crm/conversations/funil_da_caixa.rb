# Em que funil a conversa de uma caixa ganha card sozinha, e por qual etapa ela entra. Saiu do CardSyncer (#4229) para quem
# precisa dizer isso antes de a conversa existir (Crm::Entrega::PassagemDaCaixa) usar a mesma regra de quem cria o card.
module Crm::Conversations::FunilDaCaixa
  module_function

  # O Crm::PipelineInbox que cria o card, ou nil quando nenhum cria.
  def vinculo(account:, inbox_id:)
    setting = account.crm_inbox_settings.find_by(inbox_id: inbox_id)
    return if setting.present? && !(setting.crm_enabled? && setting.auto_create_card?)

    scope = account.crm_pipeline_inboxes
                   .includes(:pipeline, :default_stage)
                   .joins(:pipeline)
                   .where(inbox_id: inbox_id, auto_create_card: true)
                   .merge(Crm::Pipeline.active)
                   .order('crm_pipelines.position ASC, crm_pipeline_inboxes.id ASC')

    preferido(scope, setting) || scope.first
  end

  def entrada(vinculo)
    vinculo.default_stage || vinculo.pipeline.stages.order(:position, :id).first
  end

  def preferido(scope, setting)
    return if setting&.default_pipeline_id.blank?

    scope.find_by(pipeline_id: setting.default_pipeline_id)
  end
end
