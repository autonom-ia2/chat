# "Avisar {admin}" na linha da ligação que a agente de IA não pôde atender (#3530): sem a chave da conta, sem crédito ou
# com a chave recusada, só quem administra a conta resolve. Quem está na conversa toca o botão e os administradores da
# conta recebem no sino o problema de verdade ("Bia parou de atender ligações · Acabou o crédito da IA"), no aviso da IA
# da conta (`ia_da_conta`, #3508), com quem pediu. O toque no aviso abre a página da agente, onde está o botão que
# resolve. Um aviso por agente na lista de cada administrador: o mais novo fica no lugar dos anteriores.
#
# Uma vez por ligação: a marca fica no `meta` do registro, gravada só se ainda não existe (a condição vai no UPDATE, então
# dois toques ao mesmo tempo não avisam duas vezes). Marca e notificações na mesma transação: se a notificação falhar,
# a marca não fica e o toque seguinte avisa.
class Waha::Ligacoes::AvisoAoAdmin
  MARCA = 'admin_avisado_em'.freeze
  # No `meta` do aviso: veio da ligação que a agente não atendeu (o título e o destino do toque são outros).
  ORIGEM = 'ligacao'.freeze

  def initialize(call, quem_pediu)
    @call = call
    @quem_pediu = quem_pediu
  end

  # A linha desta ligação diz que a agente de IA não atendeu, e qual (Waha::Ligacoes::Ia::Ligacao.contar_que_nao_atendeu).
  def cabe?
    parada.present? && parada['motivo'].present? && agente.present?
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

  def parada
    resumo = @call.message&.content_attributes.to_h[Waha::Ligacoes::LinhaDaConversa::SUMMARY_KEY]
    @parada ||= resumo.is_a?(Hash) && resumo['ia_nao_atendeu'].is_a?(Hash) ? resumo['ia_nao_atendeu'] : nil
  end

  # A linha escrita antes de guardar a agente (ou a agente apagada depois): vale a que atenderia esta ligação.
  def agente
    @agente ||= parada && (Autonomia::Agents::Agent.kept.find_by(id: parada['agente_id'], account_id: @call.account_id) ||
                           Waha::Ligacoes::Ia::Decisao.new(@call).quem_atende)
  end

  def marcar!
    Call.where(id: @call.id).where("COALESCE(meta, '{}'::jsonb) ->> ? IS NULL", MARCA)
        .update_all(["meta = COALESCE(meta, '{}'::jsonb) || ?::jsonb", { MARCA => Time.current.to_i }.to_json]) # rubocop:disable Rails/SkipsModelValidations
        .positive?
  end

  # Todos os administradores da conta: a tela diz "Avisar {admin}" e "Avisamos {admin}" com o primeiro administrador
  # da conta (nomeDeQuemAdministra), então ele precisa estar entre os avisados.
  def administradores
    User.where(id: AccountUser.where(account_id: @call.account_id).administrator.select(:user_id))
  end

  def notificar(admin)
    Notification.create!(notification_type: :ia_da_conta, user: admin, account: @call.account, primary_actor: agente,
                         secondary_actor: @quem_pediu,
                         meta: { 'estado' => parada['motivo'], 'origem' => ORIGEM, 'agente' => agente.name, 'agente_id' => agente.id })
  end
end
