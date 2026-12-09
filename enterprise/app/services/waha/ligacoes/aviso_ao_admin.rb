# "Avisar {admin}" na linha da ligação que a agente de IA não pôde atender (#3530): sem a chave da conta, sem crédito ou
# com a chave recusada, só quem administra a conta resolve. Quem está na conversa toca o botão e os administradores da
# conta recebem a mesma notificação de pedido de pessoa do CRM (Crm::Entrega::AvisoSemNinguem), com quem pediu.
#
# Uma vez por ligação: a marca fica no `meta` do registro, gravada só se ainda não existe (a condição vai no UPDATE, então
# dois toques ao mesmo tempo não avisam duas vezes). Marca e notificações na mesma transação: se a notificação falhar,
# a marca não fica e o toque seguinte avisa.
class Waha::Ligacoes::AvisoAoAdmin
  MARCA = 'admin_avisado_em'.freeze

  def initialize(call, quem_pediu)
    @call = call
    @quem_pediu = quem_pediu
  end

  # A linha desta ligação diz que a agente de IA não atendeu (Waha::Ligacoes::Ia::Ligacao.contar_que_nao_atendeu).
  def cabe?
    resumo = @call.message&.content_attributes.to_h[Waha::Ligacoes::LinhaDaConversa::SUMMARY_KEY]
    resumo.is_a?(Hash) && resumo.dig('ia_nao_atendeu', 'motivo').present?
  end

  def avisar!
    avisou = Call.transaction do
      next false unless marcar!

      administradores.each { |admin| notificar(admin) }
      true
    end
    return unless avisou

    @call.reload
    @call.message&.send_update_event
  end

  private

  def marcar!
    Call.where(id: @call.id).where("COALESCE(meta, '{}'::jsonb) ->> ? IS NULL", MARCA)
        .update_all(["meta = COALESCE(meta, '{}'::jsonb) || ?::jsonb", { MARCA => Time.current.to_i }.to_json]) # rubocop:disable Rails/SkipsModelValidations
        .positive?
  end

  # Os administradores da caixa da ligação ou, sem nenhum nela, os da conta: o mesmo destino do aviso automático da
  # agente de voz (Voz::AvisoAEquipe), para o administrador de outra área não receber a ligação que não é dele.
  def administradores
    admins = AccountUser.where(account_id: @call.account_id).administrator.select(:user_id)
    @call.inbox.members.where(id: admins).presence || User.where(id: admins)
  end

  def notificar(admin)
    NotificationBuilder.new(notification_type: 'conversation_handoff_request', user: admin, account: @call.account,
                            primary_actor: @call.conversation, secondary_actor: @quem_pediu).perform
  end
end
