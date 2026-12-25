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
  # O que o agente comum, sem função, lê (`CrmPermissions`, `ConversationPolicy`, `ContactPolicy`): assim quem recebe uma
  # função que lê tudo isso, ou volta a ser agente comum, não perde a conversa.
  DO_AGENTE = %w[contact_view conversation_view crm_view crm_view_reports].freeze
  # Os avisos que `Entrega` manda também a quem cuida das integrações; os outros são só de administrador,
  # menos o do gasto, que é de quem vê os custos da conta (#4085).
  AVISOS_DAS_INTEGRACOES = %w[segredo_do_email: email_parado:].freeze
  AVISO_DO_GASTO = 'gasto:'.freeze
  # Quem lê todas as conversas das próprias caixas lê o que estas chaves deixavam ler; a primeira inclui a segunda.
  INCLUIDA_EM = {
    'conversation_unassigned_manage' => %w[conversation_view],
    'conversation_participating_manage' => %w[conversation_view conversation_unassigned_manage]
  }.freeze

  # `account_user` é o de hoje; nulo é quem saiu da conta.
  def initialize(account_user)
    @hoje = account_user
  end

  def self.de(account, user) = new(account.account_users.find_by(user_id: user.id))

  # A marca do turno do aviso que traz o custo da conta, ou do resumo que o repete (#4085): quem deixa de ver os custos deixa de
  # ver o valor na conversa. O resumo pede o acesso de todos os que ele repete. {} nos outros avisos, que não têm marca.
  def self.marca_do_aviso(aviso)
    permissoes = permissoes_do_aviso(aviso.chave, aviso.sinal)
    return {} unless permissoes.include?('financial_view')

    { CHAVE => { 'permissoes' => permissoes, 'caixas' => [], 'times' => [] } }
  end

  # O que é preciso ter para receber o aviso, ou todos os que o resumo repete: um que já se apagou conta como de administrador.
  def self.permissoes_do_aviso(chave, sinal)
    resumidos = Array(sinal.to_h['avisos'])
    chaves = resumidos.empty? ? [chave.to_s] : ::Autonomia::Guide::Aviso.where(id: resumidos).pluck(:chave)
    permissoes = chaves.map { |uma| permissao_da_chave(uma) }
    permissoes << 'administrator' if chaves.size < resumidos.size
    permissoes.uniq
  end

  def self.permissao_da_chave(chave)
    return 'financial_view' if chave.start_with?(AVISO_DO_GASTO)

    chave.start_with?(*AVISOS_DAS_INTEGRACOES) ? 'integration_manage' : 'administrator'
  end

  # O que gravar no turno que está sendo respondido.
  def marca
    return {} if @hoje.nil?

    { 'permissoes' => leituras.sort, 'caixas' => caixas.sort, 'times' => times.sort }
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

  # Saiu com um acesso que a pessoa perdeu. O turno sem marca continua à vista dela.
  def esconde?(turno) = !sem_marca?(turno) && !cabe?(turno)

  # O aviso do Guia (#935) não tem marca: vale se a pessoa ainda o receberia hoje. O resumo, se ela receberia todos os que ele
  # repete.
  def recebe_aviso?(aviso_id)
    return false if @hoje.nil?
    return true if @hoje.administrator?

    chave, sinal = ::Autonomia::Guide::Aviso.where(id: aviso_id).pick(:chave, :sinal)
    self.class.permissoes_do_aviso(chave, sinal).all? { |permissao| @hoje.permission_granted?(permissao) }
  end

  private

  def marca_de(turno)
    turno.diagnostico.is_a?(Hash) ? turno.diagnostico[CHAVE] : nil
  end

  def ainda_le?(chave)
    SO_ACAO.include?(chave) || que_deixam_ler(chave).any? { |outra| leituras.include?(outra) || @hoje.permission_granted?(outra) }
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

  # `permissions` traz o papel junto: 'administrator', 'agent' ou as chaves da função com 'custom_role'.
  def leituras
    @leituras ||= @hoje.permissions.map(&:to_s).flat_map { |chave| chave == 'agent' ? DO_AGENTE : [chave] } - ['custom_role']
  end

  # O administrador vê todas: a lista dele não diz nada, e a marca de administrador já basta.
  def caixas = @caixas ||= @hoje.administrator? ? [] : @hoje.user.inboxes.where(account_id: @hoje.account_id).pluck(:id)

  def times = @times ||= @hoje.administrator? ? [] : @hoje.user.teams.where(account_id: @hoje.account_id).pluck(:id)
end
