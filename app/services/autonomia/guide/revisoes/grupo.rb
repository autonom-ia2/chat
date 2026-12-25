# O grupo de conversas que a IA separou para ler (#4082): os itens de qualquer leitura da conta, com os filtros da tela e a
# permissão da pessoa. "As sem resposta", "as do vendedor X", "as que vieram do anúncio Y".
#
# A lista de Conversas, o filtro avançado e a Lista do CRM vão direto ao banco, numa consulta só. As outras leituras
# (ligações, notas, conversas de um contato) são lidas página a página, e o número da conversa sai de cada item.
class Autonomia::Guide::Revisoes::Grupo
  Recusado = Class.new(StandardError)

  LISTAS = %w[conversations conversations/search].freeze
  FILTRO = 'conversations/filter'.freeze
  CARDS = 'crm/cards'.freeze
  # Nestas, o item é a conversa, e o id dele é o número da tela.
  DE_CONVERSAS = %w[conversations conversas].freeze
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
  rescue CustomExceptions::Base => e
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
    when *LISTAS then ids_de(::Autonomia::Guide::Revisoes::ListaDaTela.new(@user, conferidos).escopo)
    when FILTRO then ids_de(::Autonomia::Guide::Revisoes::FiltroDaTela.new({ payload: condicoes }, @user, @account).escopo)
    when CARDS then cards.conversas_de(cards.da_lista(dos_cards))
    else @account.conversations.where(display_id: numeros).select(:id)
    end
  end

  def ids_de(escopo) = escopo.except(:includes, :preload, :order).reselect('conversations.id')

  def cards = @cards ||= ::Autonomia::Guide::Revisoes::CardsDaPessoa.new(account: @account, user: @user)

  # O filtro que a lista não lê seria ignorado, e o grupo viria maior do que o pedido.
  def conferidos
    recusa = consulta.parametros_recusados(@recurso, @parametros)
    raise Recusado, recusa if recusa

    @parametros.with_indifferent_access
  end

  def dos_cards
    filtros = @parametros.stringify_keys.except('page', 'per_page', 'sort', 'direction')
    estranhos = filtros.keys - ::Autonomia::Guide::Revisoes::CardsDaPessoa::FILTROS
    return filtros if estranhos.empty?

    raise Recusado, "crm/cards não lê #{estranhos.join(', ')}. O que ele lê: #{::Autonomia::Guide::Revisoes::CardsDaPessoa::FILTROS.join(', ')}."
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
    proprio = item['id'] if DE_CONVERSAS.include?(@recurso.split('/').last)
    [proprio, item['conversation_id'], *Array(item['conversation_ids']), *dentro]
  end

  def consulta = @consulta ||= ::Autonomia::Guide::Consulta.new(account: @account, user: @user)

  def agora = Process.clock_gettime(Process::CLOCK_MONOTONIC)
end
