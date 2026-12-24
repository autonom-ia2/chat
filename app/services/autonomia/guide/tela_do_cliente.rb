# Os botões que levam a pessoa até onde ela vê se uma ação do Guia foi feita (#4083): o card aberto, que já mostra os retornos
# dele; a Agenda, no retorno sem card; a conversa; o contato; senão, a tela do assunto. No formato dos botões de tela.
class Autonomia::Guide::TelaDoCliente
  MAX = ::Autonomia::Guide::Contexto::MAX_ITENS
  MAX_NOME = 40
  NA_AGENDA = %w[crm/follow_ups crm/meetings].freeze

  def initialize(account:, user:)
    @account = account
    @user = user
  end

  # Um botão por cliente. `alvo`: em quem a ação toca, como `AlvoDoPasso` devolve. A conversa vem pelo número da tela.
  def todas(acao, alvo)
    @acao = acao.to_s
    @alvo = alvo.to_h
    dos_cards.presence || da_agenda.presence || das_conversas.presence || dos_contatos.presence || do_assunto
  end

  private

  def dos_cards
    numeros('card_id', 'crm/cards').map do |id|
      card = @account.crm_cards.find_by(id: id)
      nome = card.contact&.name.presence || card.title if card && ::Crm::CardPolicy.new(quem_ve, card).show?
      destino('crm_kanban_index', botao('card', nome), query: { 'card_id' => id })
    end
  end

  def da_agenda = NA_AGENDA.any? { |assunto| @acao.start_with?("POST #{assunto}") } ? do_assunto : []

  def das_conversas
    numeros('conversation_id', 'conversations').map do |id|
      conversa = @account.conversations.find_by(display_id: id)
      nome = conversa.contact&.name if conversa && ::ConversationPolicy.new(quem_ve, conversa).view?
      destino('inbox_conversation', botao('conversa', nome), params: { 'conversation_id' => id })
    end
  end

  def dos_contatos
    numeros('contact_id', 'contacts').map do |id|
      contato = @account.contacts.find_by(id: id)
      nome = contato.name if contato && ::ContactPolicy.new(quem_ve, contato).show?
      destino('contacts_edit', botao('contato', nome), params: { 'contactId' => id })
    end
  end

  def do_assunto
    rota, parametros = ::Autonomia::Guide::TelaDoAssunto.de(@acao)
    [(destino(rota, traduzir(rota, default: traduzir('ver')), params: parametros.to_h.stringify_keys) if rota)].compact
  end

  # No corpo do pedido (um, ou a lista de uma macro) ou no caminho dele (`POST contacts/:id/call`).
  def numeros(campo, assunto)
    do_caminho = @alvo['id'] if @acao.start_with?("POST #{assunto}/:id")
    Array(@alvo[campo] || @alvo["#{campo}s"] || do_caminho).first(MAX)
  end

  # `botao` é o texto inteiro do botão, escrito aqui. As telas que o modelo indica não têm.
  def destino(rota, botao, params: {}, query: {})
    { 'route_name' => rota, 'params' => params, 'query' => query, 'highlight' => nil, 'botao' => botao }
  end

  def botao(tipo, nome) = nome.present? ? traduzir("#{tipo}_de", nome: nome.truncate(MAX_NOME)) : traduzir(tipo)

  # O número veio do modelo: o nome só aparece para quem vê o registro.
  def quem_ve
    @quem_ve ||= { user: @user, account: @account, account_user: @account.account_users.find_by(user_id: @user.id) }
  end

  def traduzir(chave, **opcoes) = I18n.t("autonomia.guide.sem_confirmar.botao.#{chave}", **opcoes)
end
