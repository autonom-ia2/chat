# "Quem espera" sem grupos (#3943, decisão do Rodrigo em 15/12/2026): com `sem_grupos=1`, a lista e as contagens das abas
# deixam de fora grupo, lista de transmissão e canal do WhatsApp, o critério do Crm::WhatsappGroupDetector. Ninguém ali é
# cliente esperando resposta. Com `sem_grupos=0` eles ficam. Nos dois casos as contagens levam também `grupos` (quantos há
# em cada aba), que decide se o painel mostra o botão "Mostrar grupos". Sem o parâmetro, nada muda.
module ConversaCanal::ConversationFinderSemGrupos
  def perform
    com_contagem_de_grupos(super)
  end

  def perform_meta_only
    com_contagem_de_grupos(super)
  end

  private

  # Aqui, e não no `set_up`: todos os filtros (período, pasta, link) já entraram, venham de que módulo vierem, e o número
  # de grupos é o desta lista.
  def set_count_for_all_conversations
    separar_grupos if %w[0 1].include?(params[:sem_grupos])
    super
  end

  def separar_grupos
    grupo = Crm::WhatsappGroupDetector.group_sql
    @contagem_de_grupos = contar_grupos(@conversations.where(grupo))
    @conversations = @conversations.where("NOT #{grupo}") if params[:sem_grupos] == '1'
  end

  def com_contagem_de_grupos(resultado)
    resultado[:count][:grupos] = @contagem_de_grupos if @contagem_de_grupos
    resultado
  end

  # As chaves são as das abas do painel.
  def contar_grupos(grupos)
    minhas, para_pegar, todas = grupos.unscope(:order).pick(
      Arel.sql("COUNT(*) FILTER (WHERE assignee_id = #{current_user.id.to_i})"),
      Arel.sql("COUNT(*) FILTER (WHERE #{Conversation::AWAITING_PERSON_SQL})"),
      Arel.sql('COUNT(*)')
    )
    { me: minhas, unassigned: para_pegar, all: todas }
  end
end
