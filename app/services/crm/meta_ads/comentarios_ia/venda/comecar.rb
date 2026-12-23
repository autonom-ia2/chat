# Vender na conversa (#4010): o botão "Começar a vender", tudo ou nada. Guarda o que a dona vende no cuidado e deixa alguém nosso
# respondendo o Direct, pela ordem do ComoEntra. O que falhar não deixa agente, vínculo nem venda pela metade.
#
# - Mudar o texto é a mesma entrada: a data de começo fica. `parar!` guarda o texto e deixa a atendente onde está.
# - A dona leu na tela quem ia entrar no Direct (`mostrado`). Se isso mudou antes do toque, nada é feito (`attendant_changed`), e a
#   tela mostra de novo. Já haver uma atendente respondendo nunca é surpresa: ninguém entra.
# - Dois toques juntos: o segundo espera a trava da caixa, acha a atendente do primeiro e a usa.
# - Quem muda o cuidado é conferido pelo controller do alvo. Aqui, quem alcança a caixa e, para alguém entrar no Direct, quem pode
#   mexer em agentes.
#
# A atendente nasce com uma instrução curta, sem produto, preço nem link: o que ela vende é lido do cuidado a cada turno, e o preço
# mudado no post vale no turno seguinte. `Venda::MARCA` guarda a impressão digital dessa instrução.
class Crm::MetaAds::ComentariosIa::Venda::Comecar
  VENDA = Crm::MetaAds::ComentariosIa::Venda
  Error = Crm::MetaAds::ComentariosIa::Painel::Error
  # A porta foi ocupada entre a nossa leitura e a entrada, por outro caminho que não a venda.
  PortaOcupada = Class.new(StandardError)
  Resultado = Struct.new(:agente, :criou, :broken_link, keyword_init: true)

  # painel: o do post ou anúncio. account_user: quem tocou.
  def initialize(painel:, account_user:)
    @painel = painel
    @account_user = account_user
    @inbox = painel.caixa_do_direct
  end

  # mostrado: { acao:, nome: } que a tela mostrou (ComoEntra::Entrada#na_tela). O bloco liga o cuidado, quando o toque também
  # começa a responder os comentários; roda na mesma transação.
  def call(sells_text:, mostrado: nil, &)
    @texto = sells_text.to_s.strip
    @mostrado = mostrado.to_h.symbolize_keys.slice(:acao, :nome)
    raise Error, 'not_on' unless block_given? || cuidando?

    @lido = ler_o_texto
    entrada = de_novo_se_ocuparem { gravar!(&) }
    guardar_a_versao(entrada.agente) unless entrada.usa?
    Resultado.new(agente: entrada.agente, criou: entrada.acao == 'cria', broken_link: @lido.broken_link)
  rescue ActiveRecord::RecordInvalid => e
    raise Error, "invalid_#{e.record.errors.attribute_names.first}"
  rescue ActiveRecord::RecordNotFound
    raise Error, 'not_on'
  end

  def self.parar!(painel)
    raise Error, 'not_on' if painel.cuidado.nil?

    painel.cuidado.with_lock { painel.cuidado.update!(selling_since: nil) }
  end

  private

  # O que já se sabe que não dá é dito antes de gastar a IA e de abrir a transação.
  def ler_o_texto
    conferir!
    VENDA::LerOTexto.new(account: @inbox.account, texto: @texto).call
  end

  def conferir!
    raise Error, 'sale_unavailable' unless @inbox&.instagram_direct? && VENDA::Ativa.ligada?(@inbox.account)
    raise Error, 'not_inbox_member' unless Autonomia::Agents::CaixaAlcancavel.new(account_user: @account_user).alcanca?(@inbox)
    raise Error, 'invalid_sells_text' unless @texto.length.between?(1, Crm::MetaAdsCommentCare::SELLS_TEXT_LIMIT)

    quem_entra!
  end

  def quem_entra!
    como = VENDA::ComoEntra.new(@inbox)
    entrada = como.entrada || raise(Error, como.recusa)
    return entrada if entrada.usa?
    raise Error, 'agent_not_allowed' unless @account_user.permission_granted?('autonomia_manage')
    raise Error, 'attendant_changed' unless entrada.na_tela == @mostrado

    entrada
  end

  def cuidando?
    @painel.cuidado&.status == 'on'
  end

  def de_novo_se_ocuparem(&)
    tentativas ||= 0
    ActiveRecord::Base.transaction(requires_new: true, &)
  rescue PortaOcupada
    raise Error, 'attendant_changed' if (tentativas += 1) > 1

    retry
  end

  def gravar!
    uma_vez_por_caixa!
    yield if block_given?
    # O outro toque pode ter mudado o cuidado enquanto este esperava.
    @painel.cuidado&.lock!
    raise Error, 'not_on' unless cuidando?

    entrada = quem_entra!
    entrada.agente ||= nova(entrada.nome)
    por_no_direct!(entrada.agente) unless entrada.usa?
    vender!
    entrada
  end

  # Vale até o fim da transação. Não é a trava da linha da caixa: a ordem de quem mexe no Direct é agente e depois caixa.
  def uma_vez_por_caixa!
    chave = ActiveRecord::Base.sanitize_sql_array(['SELECT pg_advisory_xact_lock(hashtext(?))', "comentarios_ia/venda/#{@inbox.id}"])
    ActiveRecord::Base.connection.execute(chave)
  end

  def vender!
    @painel.cuidado.update!(sells_text: @texto, sells_excerpts: @lido.excerpts, inbox_id: @inbox.id,
                            selling_since: @painel.cuidado.selling_since || Time.current)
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
