# Vender na conversa (#4010): põe alguém nosso respondendo o Direct, pela ordem do ComoEntra. É a mesma entrada do "Começar a vender" (Comecar)
# e do "Colocar de volta" (DeVolta). O que falhar não deixa agente nem vínculo pela metade.
#
# - A dona leu na tela quem ia entrar no Direct (`mostrado`). Se isso mudou antes do toque, nada é feito (`attendant_changed`), e a
#   tela mostra de novo. Já haver uma atendente respondendo nunca é surpresa: ninguém entra.
# - Dois toques juntos: o segundo espera a trava da caixa, acha a atendente do primeiro e a usa.
# - Quem alcança a caixa e, para alguém entrar no Direct, quem pode mexer em agentes.
#
# A atendente nasce com uma instrução curta, sem produto, preço nem link: o que ela vende é lido do cuidado a cada turno, e o preço
# mudado no post vale no turno seguinte. `Venda::MARCA` guarda a impressão digital dessa instrução.
class Crm::MetaAds::ComentariosIa::Venda::Atendente
  VENDA = Crm::MetaAds::ComentariosIa::Venda
  Error = Crm::MetaAds::ComentariosIa::Painel::Error
  # A porta foi ocupada entre a nossa leitura e a entrada, por outro caminho que não a venda.
  PortaOcupada = Class.new(StandardError)

  # Um de cada vez nesta caixa: quem começa e quem para de vender. Vale até o fim da transação de quem chama. Não é a trava da linha da
  # caixa: a ordem de quem mexe no Direct é agente e depois caixa.
  def self.travar_a_caixa!(inbox)
    chave = ActiveRecord::Base.sanitize_sql_array(['SELECT pg_advisory_xact_lock(hashtext(?))', "comentarios_ia/venda/#{inbox.id}"])
    ActiveRecord::Base.connection.execute(chave)
  end

  # mostrado: { acao:, nome: } que a tela mostrou (ComoEntra::Entrada#na_tela). account_user: quem tocou.
  def initialize(inbox:, account_user:, mostrado: nil)
    @inbox = inbox
    @account_user = account_user
    @mostrado = mostrado.to_h.symbolize_keys.slice(:acao, :nome)
  end

  # O que já se sabe que não dá, dito antes de gastar a IA e de abrir a transação.
  def conferir!
    raise Error, 'sale_unavailable' unless @inbox&.instagram_direct? && VENDA::Ativa.ligada?(@inbox.account)
    raise Error, 'not_inbox_member' unless Autonomia::Agents::CaixaAlcancavel.new(account_user: @account_user).alcanca?(@inbox)

    quem_entra!
  end

  # Tudo ou nada, com o que os blocos gravam: `antes` roda com a caixa travada e antes de alguém entrar; o bloco, depois. -> a Entrada, com o
  # agente.
  def entrar!(antes: nil, &)
    entrada = de_novo_se_ocuparem { por_alguem!(antes, &) }
    guardar_a_versao(entrada.agente) unless entrada.usa?
    entrada
  end

  private

  def quem_entra!
    como = VENDA::ComoEntra.new(@inbox)
    entrada = como.entrada || raise(Error, como.recusa)
    return entrada if entrada.usa?
    raise Error, 'agent_not_allowed' unless @account_user.permission_granted?('autonomia_manage')
    raise Error, 'attendant_changed' unless entrada.na_tela == @mostrado

    entrada
  end

  def de_novo_se_ocuparem(&)
    tentativas ||= 0
    ActiveRecord::Base.transaction(requires_new: true, &)
  rescue PortaOcupada
    raise Error, 'attendant_changed' if (tentativas += 1) > 1

    retry
  end

  def por_alguem!(antes)
    self.class.travar_a_caixa!(@inbox)
    antes&.call
    entrada = quem_entra!
    entrada.agente ||= nova(entrada.nome)
    por_no_direct!(entrada.agente) unless entrada.usa?
    yield if block_given?
    entrada
  end

  def nova(nome)
    conta = @inbox.account
    instrucao = I18n.with_locale(conta.locale) { I18n.t('meta_ads_sale.attendant_instruction') }.strip
    Autonomia::Agents::Agent.create!(
      account: conta, created_by: @account_user.user, name: nome, agent_type: 'custom', mode: :manual, actuation: :external,
      status: :draft, enabled: false, instruction: instrucao, scaffold: Api::V1::Accounts::Autonomia::AgentsController::MANUAL_SCAFFOLD,
      config: { 'base' => Autonomia::Agents::PromptParts::SegmentoDoAgente.marca(conta), VENDA::MARCA => VENDA.impressao(instrucao) }.compact
    )
  end

  def por_no_direct!(agente)
    return agente.with_lock { agente.update!(status: :active, enabled: true) } if ja_e_a_porta?(agente)

    resultado = Autonomia::Agents::Operate::InboxConnector.new(agent: agente, inbox: @inbox, ativar: true).perform(connect: true)
    return if resultado.success?
    raise PortaOcupada if resultado.error == :inbox_already_connected

    raise Error, resultado.error == :inbox_has_webhook_bot ? 'outside_bot' : 'attendant_not_connected'
  end

  def ja_e_a_porta?(agente)
    Autonomia::Agents::QuemResponde.porta_da_caixa(@inbox)&.agent == agente
  end

  # Como em todo agente que nasce com instrução: o histórico é auditoria, e falhar nele não desfaz a venda.
  def guardar_a_versao(agente)
    agente.record_instruction_version!(reason: 'manual_edit', created_by: agente.created_by) if agente.config.to_h.key?(VENDA::MARCA)
  rescue StandardError => e
    Rails.logger.error("[comentarios_ia] venda: versao da instrucao nao gravada agent=#{agente.id}: #{e.class.name}")
  end
end
