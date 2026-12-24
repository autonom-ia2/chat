# As sugestões de card que uma marca de "Este contato é" encerrou (Crm::Relacao::Marcar) voltam a esperar uma pessoa quando
# a marca é desfeita (#4063). Elas guardam em `updated_at` a hora exata da marca, e é por ela que se sabe quais são. Fica
# encerrada a que venceu por outro motivo, a que foi trocada por outra e a que deixou de fazer sentido.
#
# Quem chama já travou o contato, e avisa o painel Assuntos das conversas devolvidas.
#
#   Crm::Relacao::DevolverSugestoes.new(contact:, marca:).perform -> [Conversation]
class Crm::Relacao::DevolverSugestoes
  # Os estados de uma decisão que chegou a esperar uma pessoa: só ela toma o lugar da sugestão anterior.
  JA_SUGERIDA = %w[suggested accepted dismissed expired].freeze

  # `marca`: a hora da marca que está sendo desfeita.
  def initialize(contact:, marca:)
    @contact = contact
    @marca = marca
  end

  # Uma sugestão por conversa, a mais nova: se outra veio depois da marca, nenhuma destas volta.
  def perform
    trocadas = decisoes.where(state: JA_SUGERIDA).where.not(updated_at: ..@marca).select(:conversation_id)
    voltam = decisoes.where(state: 'expired', updated_at: @marca).where.not(conversation_id: trocadas)
                     .includes(:conversation, :pipeline, :card).order(id: :desc).lock.to_a.uniq(&:conversation_id)
                     .select { |sugestao| ainda_vale?(sugestao) }

    Crm::SubjectDecision.where(id: voltam.map(&:id)).update_all(state: 'suggested', updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    voltam.map(&:conversation)
  end

  private

  # O funil que saiu da caixa enquanto o contato estava marcado teria expirado a sugestão (Crm::Caixas::Gravador). Voltar a
  # um assunto não tem funil.
  def ainda_vale?(sugestao)
    funil = sugestao.pipeline
    na_caixa = funil.nil? || funil.pipeline_inboxes.exists?(inbox_id: sugestao.conversation.inbox_id)
    na_caixa && Crm::Subjects::SuggestionResponder.applicable?(sugestao)
  end

  def decisoes
    conversas = Conversation.where(account_id: @contact.account_id, contact_id: @contact.id).select(:id)
    Crm::SubjectDecision.where(account_id: @contact.account_id, conversation_id: conversas)
  end
end
