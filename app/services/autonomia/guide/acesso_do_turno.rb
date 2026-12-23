# Com que acesso o Guia respondeu, e se ele ainda cabe no acesso de hoje (#4082, memória PR 3).
#
# A resposta guardada foi montada com a permissão que a pessoa tinha. Quem perdeu uma caixa, um time ou uma parte da função
# não pode ouvir de novo, pela memória do Guia, o que não pode mais ver. Quem ganhou acesso não perde nada.
#
# A marca fica em `turnos.diagnostico['acesso']`, sem coluna nova.
class Autonomia::Guide::AcessoDoTurno
  CHAVE = 'acesso'.freeze
  # As chaves que só deixam agir: perdê-las não esconde o que já foi lido.
  SO_ACAO = %w[conversation_message_delete contact_export contact_delete crm_manage_cards crm_move_cards crm_delete_cards
               crm_export campaign_send grant_above_own].freeze
  # Quem lê todas as conversas das próprias caixas lê o que estas chaves deixavam ler; a primeira inclui a segunda.
  INCLUIDA_EM = {
    'conversation_unassigned_manage' => %w[conversation_view],
    'conversation_participating_manage' => %w[conversation_view conversation_unassigned_manage]
  }.freeze

  # `account_user` é o de hoje; nulo é quem saiu da conta.
  def initialize(account_user)
    @hoje = account_user
  end

  # O que gravar no turno que está sendo respondido.
  def marca
    return {} if @hoje.nil?

    { 'permissoes' => permissoes.sort, 'caixas' => caixas.sort, 'times' => times.sort }
  end

  def cabe?(turno)
    return false if @hoje.nil?
    return true if @hoje.administrator?

    antes = marca_de(turno)
    return false if antes.blank?

    Array(antes['permissoes']).all? { |chave| ainda_le?(chave) } &&
      perdidos(antes['caixas'], caixas, :inboxes).empty? && perdidos(antes['times'], times, :teams).empty?
  end

  # Turno de antes desta marca existir, ou aviso do Guia: não dá para saber com que acesso saiu.
  def sem_marca?(turno) = marca_de(turno).blank?

  # O aviso (#935) vai para administrador e, em alguns casos, para quem cuida das integrações (`Entrega`).
  def recebe_avisos?
    @hoje&.permission_granted?('integration_manage') == true
  end

  private

  def marca_de(turno)
    turno.diagnostico.is_a?(Hash) ? turno.diagnostico[CHAVE] : nil
  end

  def ainda_le?(chave)
    SO_ACAO.include?(chave) || que_deixam_ler(chave).any? { |outra| permissoes.include?(outra) || @hoje.permission_granted?(outra) }
  end

  # Quem trocou `x_manage` por `x_view` continua lendo, e o `crm_admin` lê todo o CRM.
  def que_deixam_ler(chave)
    [chave, ("#{chave.delete_suffix('_manage')}_view" if chave.end_with?('_manage')),
     ('crm_admin' if chave.start_with?('crm_')), *INCLUIDA_EM[chave]].compact
  end

  # Só conta como perdido o que ainda existe na conta: caixa apagada não é acesso tirado da pessoa.
  def perdidos(antes, agora, tipo)
    faltam = Array(antes) - agora
    faltam.empty? ? faltam : faltam & existentes(tipo)
  end

  def existentes(tipo)
    @existentes ||= {}
    @existentes[tipo] ||= @hoje.account.public_send(tipo).pluck(:id)
  end

  def permissoes = @permissoes ||= @hoje.permissions.map(&:to_s)

  # O administrador vê todas: a lista dele não diz nada, e a marca de administrador já basta.
  def caixas = @caixas ||= @hoje.administrator? ? [] : @hoje.user.inboxes.where(account_id: @hoje.account_id).pluck(:id)

  def times = @times ||= @hoje.administrator? ? [] : @hoje.user.teams.where(account_id: @hoje.account_id).pluck(:id)
end
