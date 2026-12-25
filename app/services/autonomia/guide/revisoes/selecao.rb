# Quais conversas a revisão lê (#3158, B8b): o filtro que o modelo montou, com a permissão de quem pergunta.
#
# O Guia é de todos (#3117), e o Copilot é só de administrador: aqui, quem não é administrador só revisa as conversas
# que vê na caixa (`Conversations::PermissionFilterService`, com `for_reading`, como a lista de conversas).
#
# O período são dias de calendário no fuso da conta (`de` e `ate` incluídos). Com `notas`, vale a data da nota de
# satisfação; com `vendas` (perdida ou ganha), a data em que a venda fechou; sem nenhum dos dois, a data em que a conversa
# começou. A ordem é da mais nova para a mais antiga.
#
# `grupo` (qualquer leitura da conta, `Revisoes::Grupo`) e `conversas` (os números já lidos) separam o que os filtros daqui
# não separam (#4082). Somam-se aos outros filtros, e com eles o período é opcional.
class Autonomia::Guide::Revisoes::Selecao
  Recusado = Class.new(StandardError)

  GRUPO = ::Autonomia::Guide::Revisoes::Grupo
  NOTAS = (1..5)
  STATUS = Conversation.statuses.keys.freeze
  GRUPO_ERRADO = 'grupo precisa ser um objeto JSON com recurso e parametros, como em ler_da_conta.'.freeze

  attr_reader :de, :ate

  def initialize(account:, user:, params:)
    @account = account
    @user = user
    @params = params.to_h.stringify_keys
    ler_datas
  end

  # -> os ids das conversas, das mais novas, até `Revisao::MAX_IDS`.
  def ids
    @ids ||= escopo.order(id: :desc).limit(::Autonomia::Guide::Revisao::MAX_IDS).pluck(:id)
  end

  # Quantas atendem ao filtro, mesmo as que não couberam em `ids`.
  def total = ids.size < ::Autonomia::Guide::Revisao::MAX_IDS ? ids.size : escopo.count

  # O pedido é de vendas, sem outro filtro, e todas couberam: a conta das que não têm conversa fecha com a do funil.
  def so_vendas? = vendas.present? && selecao.except('de', 'ate').size == 1 && total == ids.size

  # O grupo tinha mais conversas do que deu para juntar?
  def incompleta? = grupo&.incompleto? == true

  def periodo
    dias = [de, ate].map { |dia| dia&.strftime('%d/%m/%Y') }
    return 'sem período' if dias.none?
    return dias.join(' a ') if dias.all?

    de ? "desde #{dias.first}" : "até #{dias.last}"
  end

  # As vendas do pedido, ou nil quando ele não fala de venda.
  def vendas
    return if desfecho.nil?

    @vendas ||= ::Autonomia::Guide::Revisoes::Vendas.new(account: @account, user: @user, desfecho: desfecho, periodo: inicio...fim)
  end

  # O filtro como ficou, para o cartão, o registro e a IA saberem como as conversas foram escolhidas.
  def selecao
    { 'de' => de&.iso8601, 'ate' => ate&.iso8601, 'notas' => notas.presence, 'vendas' => desfecho, 'etiqueta' => etiqueta,
      'caixa_id' => caixa_id, 'agente_id' => agente_id, 'status' => status, 'grupo' => pedido_do_grupo,
      'conversas_escolhidas' => numeros.size.nonzero? }.compact
  end

  private

  def escopo
    escopo = Conversations::PermissionFilterService.new(@account.conversations, @user, @account, for_reading: true).perform
    escopo = do_periodo(escopo)
    escopo = escopo.tagged_with(etiqueta) if etiqueta
    escopo = escopo.where(id: grupo.conversas) if grupo
    escopo.where({ inbox_id: caixa_id, assignee_id: agente_id, status: status, display_id: numeros.presence }.compact)
  rescue GRUPO::Recusado => e
    raise Recusado, e.message
  end

  def grupo
    @grupo ||= pedido_do_grupo && GRUPO.new(account: @account, user: @user, pedido: pedido_do_grupo)
  end

  # Vem da IA como texto JSON, e da revisão guardada já como objeto.
  def pedido_do_grupo
    return @pedido_do_grupo if defined?(@pedido_do_grupo)

    bruto = @params['grupo'].presence
    lido = bruto.is_a?(String) ? JSON.parse(bruto) : bruto
    raise Recusado, GRUPO_ERRADO unless bruto.nil? || (lido.is_a?(Hash) && lido['recurso'].present?)

    @pedido_do_grupo = lido
  rescue JSON::ParserError
    raise Recusado, GRUPO_ERRADO
  end

  # Um que não é número não sai calado: sem nenhum, a leitura seria da conta inteira.
  def numeros
    @numeros ||= Array(@params['conversas']).map do |numero|
      lido = Integer(numero.to_s.strip.delete_prefix('#'), 10, exception: false)
      raise Recusado, "conversas é a lista dos números das conversas, e veio #{numero.inspect}." unless lido&.positive?

      lido
    end.uniq
  end

  def do_periodo(escopo)
    return (de || ate ? escopo.where(created_at: inicio...fim) : escopo) if notas.empty? && vendas.nil?

    escopo = com_nota(escopo) if notas.any?
    vendas ? escopo.where(id: vendas.conversas) : escopo
  end

  def com_nota(escopo)
    respostas = CsatSurveyResponse.where(account_id: @account.id, rating: notas, created_at: inicio...fim)
    escopo.where(id: respostas.select(:conversation_id))
  end

  def ler_datas
    @de = dia('de')
    @ate = dia('ate')
    raise Recusado, 'ate não pode vir antes de de.' if @de && @ate && @ate < @de
  rescue Date::Error
    raise Recusado, 'de e ate precisam ser datas no formato AAAA-MM-DD.'
  end

  # Sem conversas já separadas, o período diz quais são. `conversas_escolhidas` é como elas ficam no filtro guardado.
  def dia(nome)
    valor = @params[nome].to_s.strip
    Date.iso8601(valor) unless valor.empty? && @params.values_at('grupo', 'conversas', 'conversas_escolhidas').any?(&:present?)
  end

  def fuso = Filters::DateFilterHelper.fuso_da_conta(@account)
  def inicio = de&.in_time_zone(fuso)
  def fim = ate&.next_day&.in_time_zone(fuso)

  def notas
    @notas ||= Array(@params['notas']).map(&:to_i).select { |nota| NOTAS.cover?(nota) }.uniq.sort
  end

  def desfecho
    valor = @params['vendas'].to_s.presence
    return nil if valor.nil?
    return valor if ::Autonomia::Guide::Revisoes::Vendas::DESFECHOS.key?(valor)

    raise Recusado, "vendas precisa ser um destes: #{::Autonomia::Guide::Revisoes::Vendas::DESFECHOS.keys.join(', ')}."
  end

  def etiqueta = @params['etiqueta'].to_s.strip.presence
  def caixa_id = inteiro('caixa_id')
  def agente_id = inteiro('agente_id')

  def status
    valor = @params['status'].to_s.presence
    return nil if valor.nil?
    raise Recusado, "status precisa ser um destes: #{STATUS.join(', ')}." unless STATUS.include?(valor)

    valor
  end

  def inteiro(nome)
    valor = @params[nome].to_s.strip
    valor.empty? ? nil : Integer(valor, 10)
  rescue ArgumentError
    raise Recusado, "#{nome} precisa ser o número lido da conta."
  end
end
