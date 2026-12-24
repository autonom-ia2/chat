# As sugestões de card que esperam uma pessoa seguem a marca de "Este contato é" (Crm::Relacao::Marcar): fora do funil,
# elas se encerram; desfeita a marca, as que ela encerrou voltam a esperar (#4063). A encerrada guarda em `updated_at` a
# hora exata da marca, e é por ela que se sabe quais são.
#
# Quem chama já travou o contato, e avisa o painel Assuntos das conversas que voltam na resposta.
#
#   Crm::Relacao::Sugestoes.new(contact).encerrar        -> [Conversation]
#   Crm::Relacao::Sugestoes.new(contact).devolver(marca) -> [Conversation]
class Crm::Relacao::Sugestoes
  # Os estados de uma decisão que chegou a esperar uma pessoa: só ela toma o lugar da sugestão anterior.
  JA_SUGERIDA = %w[suggested accepted dismissed expired].freeze

  def initialize(contact)
    @contact = contact
  end

  # Trava as que encerra. A hora é a da marca, já gravada no contato: é o que liga uma à outra em `devolver`.
  def encerrar
    sugestoes = decisoes.suggested.lock.pluck(:id, :conversation_id)
    return [] if sugestoes.empty?

    gravar(sugestoes.map(&:first), 'expired', @contact.relacao_marcada_em || Time.current)
    Conversation.where(id: sugestoes.map(&:last).uniq).to_a
  end

  # `marca`: a hora da marca que está sendo desfeita. Uma sugestão por conversa, a mais nova: se outra veio depois da marca,
  # nenhuma destas volta. Fica encerrada também a que venceu por outro motivo e a que deixou de fazer sentido.
  def devolver(marca)
    trocadas = decisoes.where(state: JA_SUGERIDA).where.not(updated_at: ..marca).select(:conversation_id)
    voltam = decisoes.where(state: 'expired', updated_at: marca).where.not(conversation_id: trocadas)
                     .includes(:conversation, :pipeline, :card).order(id: :desc).lock.to_a.uniq(&:conversation_id)
                     .select { |sugestao| ainda_vale?(sugestao) }

    gravar(voltam.map(&:id), 'suggested', Time.current)
    voltam.map(&:conversation)
  end

  private

  def gravar(ids, estado, quando)
    Crm::SubjectDecision.where(id: ids).update_all(state: estado, updated_at: quando) # rubocop:disable Rails/SkipsModelValidations
  end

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
