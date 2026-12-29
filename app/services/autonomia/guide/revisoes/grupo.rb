# O grupo de conversas que a IA separou para ler (#4082): os itens de qualquer leitura da conta, com os filtros da tela e a
# permissão da pessoa. "As sem resposta", "as do vendedor X", "as que vieram do anúncio Y".
#
# A lista de Conversas, o filtro avançado e a Lista do CRM vão direto ao banco, numa consulta só. As outras leituras
# (ligações, notas) são lidas página a página, e o número da conversa sai de cada item. As conversas de um contato ou de uma
# empresa também vão ao banco: a tela mostra só as últimas 20 ou 25, e a leitura é de todas.
class Autonomia::Guide::Revisoes::Grupo
  Recusado = Class.new(StandardError)

  LISTAS = %w[conversations conversations/search].freeze
  FILTRO = 'conversations/filter'.freeze
  CARDS = 'crm/cards'.freeze
  # Nestas, o item é a conversa, e o id dele é o número da tela. Nas outras o id é de outra coisa: num relatório, do atendente.
  DE_CONVERSAS = %w[contacts/:contact_id/conversations search/conversations].freeze
  # A leitura -> o parâmetro dela que diz de quem são as conversas.
  DO_CONTATO = { 'contacts/:contact_id/conversations' => 'contact_id', 'relacionamentos/pessoas/:id/conversas' => 'id' }.freeze
  DA_EMPRESA = { 'companies/:company_id/conversations' => 'company_id', 'relacionamentos/empresas/:id/conversas' => 'id' }.freeze
  VALORES = ::Autonomia::Guide::Revisoes::ValoresDosFiltros
  DENTRO = %w[conversation source_conversation].freeze
  # Tempo para começar a ler mais uma página: a pessoa está esperando a resposta.
  PRAZO = 30

  # `pedido`: { 'recurso' => ..., 'parametros' => {...} }, como em `ler_da_conta`.
  def initialize(account:, user:, pedido:)
    @account = account
    @user = user
    @recurso = pedido['recurso'].to_s.strip.delete_prefix('/')
    @parametros = pedido['parametros'].to_h
  end

  # -> o que vai em `where(id: ...)`.
  def conversas
    @conversas ||= como_a_pessoa { escolher }
  rescue CustomExceptions::Base, VALORES::Estranho => e
    raise Recusado, e.message
  rescue ActiveRecord::RecordNotFound
    raise Recusado, "Um dos ids do grupo (#{@recurso}) não existe nesta conta."
  end

  # A leitura página a página parou antes do fim?
  def incompleto? = @incompleto == true

  private

  # A lista e o filtro da tela leem quem pergunta do `Current`, como na requisição.
  def como_a_pessoa
    antes = [Current.account, Current.user, Current.account_user]
    Current.account = @account
    Current.user = @user
    Current.account_user = @account.account_users.find_by(user_id: @user.id)
    yield
  ensure
    Current.account, Current.user, Current.account_user = antes
  end

  def escolher
    case @recurso
    when *LISTAS then ids_de(::Autonomia::Guide::Revisoes::ListaDaTela.new(@user, da_lista).escopo)
    when FILTRO then ids_de(::Autonomia::Guide::Revisoes::FiltroDaTela.new({ payload: condicoes }, @user, @account).escopo)
    when CARDS then cards.conversas_de(cards.da_lista(dos_cards))
    else pessoas ? todas_das(pessoas) : @account.conversations.where(display_id: numeros).select(:id)
    end
  end

  # Os contatos de quem são as conversas, ou nil nas outras leituras. Com `conversation_id`, a tela traz só as vizinhas dela.
  def pessoas
    dados = @parametros.stringify_keys
    return if dados['conversation_id'].present?
    return @account.contacts.where(id: dados[DO_CONTATO[@recurso]]).select(:id) if DO_CONTATO.key?(@recurso)

    @account.contacts.where(company_id: dados[DA_EMPRESA[@recurso]]).select(:id) if DA_EMPRESA.key?(@recurso)
  end

  # A leitura da tela vem antes: é ela que diz se a pessoa pode ver este contato ou esta empresa.
  def todas_das(pessoas)
    lista_da(1)
    ids_de(::Contacts::ConversasLegiveis.call(pessoas, user: @user, account: @account))
  end

  def ids_de(escopo) = escopo.except(:includes, :preload, :order).reselect('conversations.id')

  def cards = @cards ||= ::Autonomia::Guide::Revisoes::CardsDaPessoa.new(account: @account, user: @user)

  # O filtro que a lista não lê seria ignorado, e o grupo viria maior do que o pedido.
  def conferidos
    recusa = consulta.parametros_recusados(@recurso, @parametros)
    raise Recusado, recusa if recusa

    @parametros
  end

  def da_lista = VALORES.new(conferidos, VALORES::DE_CONVERSAS).conferidos.with_indifferent_access

  def dos_cards
    filtros = @parametros.stringify_keys.except('page', 'per_page', 'sort', 'direction')
    existem = ::Autonomia::Guide::Revisoes::CardsDaPessoa::FILTROS
    estranhos = filtros.keys - existem
    raise Recusado, "crm/cards não lê #{estranhos.join(', ')}. O que ele lê: #{existem.join(', ')}." if estranhos.any?

    filtros = VALORES.new(filtros, VALORES::DE_CARDS).conferidos
    fora = cards.fora_do_alcance(filtros)
    return filtros if fora.empty?

    raise Recusado, "O perfil de quem perguntou não filtra os cards por #{fora.join(', ')}."
  end

  def condicoes
    lista = @parametros.stringify_keys['payload']
    unless lista.is_a?(Array) && lista.any? && lista.all?(Hash)
      raise Recusado, 'conversations/filter pede "payload": a lista de condições, cada uma com attribute_key, filter_operator, values e ' \
                      'query_operator ("and" ou "or"; nulo na última).'
    end
    # O que veio fora do payload seria ignorado, e o grupo viria maior do que o pedido.
    fora = @parametros.stringify_keys.keys - %w[payload page]
    raise Recusado, "conversations/filter só lê o payload; #{fora.join(', ')} entra nele como mais uma condição." if fora.any?

    lista.map(&:with_indifferent_access)
  end

  def numeros
    achados = []
    anterior = nil
    comeco = agora
    1.step do |pagina|
      lista = lista_da(pagina)
      # A leitura sem páginas devolve a mesma lista outra vez.
      break if lista.empty? || lista == anterior

      anterior = lista
      achados |= lista.flat_map { |item| do_item(item) }.compact
      @incompleto = achados.size >= ::Autonomia::Guide::Revisao::MAX_IDS || agora - comeco > PRAZO
      break if incompleto?
    end
    achados
  end

  def lista_da(pagina)
    lista = ::Autonomia::Guide::Resumo.lista_em(consulta.json(@recurso, conferidos, 'page' => pagina))
    lista || raise(Recusado, "#{@recurso} não devolve uma lista de conversas.")
  rescue ::Autonomia::Guide::Consulta::Recusada => e
    raise Recusado, e.message
  end

  # A `Consulta` já entrega o número da tela (`NumeroDaConversa`).
  def do_item(item)
    return [] unless item.is_a?(Hash)

    dentro = DENTRO.filter_map { |campo| item[campo]['id'] if item[campo].is_a?(Hash) }
    proprio = item['id'] if DE_CONVERSAS.include?(@recurso)
    [proprio, item['conversation_id'], *Array(item['conversation_ids']), *dentro]
  end

  def consulta = @consulta ||= ::Autonomia::Guide::Consulta.new(account: @account, user: @user)

  def agora = Process.clock_gettime(Process::CLOCK_MONOTONIC)
end
