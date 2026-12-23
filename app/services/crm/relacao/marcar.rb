# Este contato é (#2084/#2085): grava a relação escolhida na tela. Ao tirar o contato do funil (parceiro do mercado,
# não é negócio), as sugestões de card que ainda esperam uma pessoa nas conversas dele expiram na hora (decisão do
# Rodrigo: ninguém recusa uma por uma), e, se a pessoa escolheu "Arquivar", os cards abertos dele que ela pode arquivar
# são arquivados pelo mesmo lote do CRM (Crm::Cards::BulkAction 'delete', que confere de novo card a card).
#
# Os cards que contam são os mesmos da pergunta "Arquivar?" (`arquivaveis`): abertos, que a pessoa vê e que a regra
# deixa arquivar (Crm::CardPolicy#destroy?). Card escondido dela não entra em conta nenhuma, nem no que ficou aberto.
#
# Guarda quando e quem marcou (#4009), também em "Interessado": é uma resposta, e a tela não pergunta de novo. `desfazer`
# volta ao contato que ninguém marcou, e a pergunta pode aparecer outra vez. Só desfaz a marca da própria pessoa: se outra
# marcou nesse meio-tempo, nada muda. As sugestões que aquela marca encerrou voltam (#4063): elas guardam em `updated_at` a
# hora exata da marca, e é por ela que se sabe quais são. Fica encerrada a que venceu por outro motivo, a que foi trocada
# por outra e a que deixou de fazer sentido.
#
# `marca_vista`: a hora da marca que a tela mostrava, em segundos, ou nil quando ninguém tinha marcado. Se o contato já tem outra, a
# tela está velha: nada é gravado, e o resultado traz `recusada`. Sem ela, vale a escolha de agora, como em "Este contato é".
#
#   Crm::Relacao::Marcar.new(contact:, user:, account_user:, relacao:, arquivar_cards:, desfazer:, marca_vista:).perform
#   -> { relacao:, cards_arquivados:, cards_nao_arquivados: }, e `recusada: true` quando a tela estava velha
class Crm::Relacao::Marcar
  QUALQUER_MARCA = Object.new.freeze
  # Os estados de uma decisão que chegou a esperar uma pessoa: só ela toma o lugar da sugestão anterior.
  JA_SUGERIDA = %w[suggested accepted dismissed expired].freeze

  def self.arquivaveis(contact:, user:, account_user:)
    abertos = contact.account.crm_cards.where(contact_id: contact.id, status: :open)
    visiveis = Crm::Cards::VisibleScopeQuery.new(scope: abertos, account: contact.account, user: user, account_user: account_user).perform
    contexto = { user: user, account: contact.account, account_user: account_user }
    visiveis.order(:id).select { |card| Pundit.policy!(contexto, card).destroy? }
  end

  # rubocop:disable Metrics/ParameterLists -- o pedido da tela
  def initialize(contact:, user:, account_user:, relacao:, arquivar_cards: false, desfazer: false, marca_vista: QUALQUER_MARCA)
    @contact = contact
    @user = user
    @account_user = account_user
    @desfazer = desfazer
    @relacao = relacao.to_s
    @arquivar_cards = arquivar_cards
    @marca_vista = marca_vista
  end
  # rubocop:enable Metrics/ParameterLists

  def perform
    return desfazer if @desfazer

    conversas = nil
    # Travado e relido: sem isso, quem confirma "Interessado" numa tela velha poria o nome dele na marca que outra pessoa acabou de pôr.
    @contact.with_lock do
      next if tela_velha?

      @contact.update!(relacao: @relacao, **marcacao)
      conversas = fora? ? expirar_sugestoes : []
    end
    return sem_mudar(recusada: true) if conversas.nil?

    avisar(conversas)
    com_os_cards
  end

  private

  # O painel Assuntos dessas conversas lê de novo.
  def avisar(conversas)
    conversas.each { |conversa| Crm::Subjects::Notifier.notify(conversa) }
  end

  def com_os_cards
    arquivados = fora? && @arquivar_cards ? arquivar : { updated: [], failed: [] }
    { relacao: @contact.relacao, cards_arquivados: arquivados[:updated].size, cards_nao_arquivados: arquivados[:failed].size }
  end

  # A conferência e a gravação com o contato travado: a marca que outra pessoa pôs um instante antes não se perde.
  def desfazer
    conversas = nil
    @contact.with_lock do
      next if tela_velha?

      conversas = minha_marca? ? desmarcar : []
    end
    return sem_mudar(recusada: true) if conversas.nil?

    avisar(conversas)
    sem_mudar
  end

  def minha_marca?
    @user.present? && @contact.relacao_marcada_por_id == @user.id
  end

  def desmarcar
    conversas = devolver_sugestoes
    @contact.update!(relacao: :interessado, relacao_marcada_em: nil, relacao_marcada_por_id: nil)
    conversas
  end

  def sem_mudar(**extra)
    { relacao: Crm::Relacao.que_vale(@contact), cards_arquivados: 0, cards_nao_arquivados: 0, **extra }
  end

  def tela_velha?
    !@marca_vista.equal?(QUALQUER_MARCA) && @contact.relacao_marcada_em&.to_i != @marca_vista
  end

  # A tela confere a marca pela hora em segundos: duas no mesmo segundo pareceriam a mesma, e o "Desfazer" de uma apagaria a outra.
  def marcacao
    anterior = @contact.relacao_marcada_em
    { relacao_marcada_em: [Time.current, anterior && (anterior + 1.second)].compact.max, relacao_marcada_por_id: @user&.id }
  end

  def fora?
    !@contact.relacao_interessado?
  end

  # Trava as sugestões que expira e devolve as conversas delas, para o painel Assuntos ler de novo. A hora é a da marca, já
  # gravada no contato: é o que liga uma à outra no `desfazer`.
  def expirar_sugestoes
    sugestoes = decisoes.suggested.lock.pluck(:id, :conversation_id)
    return [] if sugestoes.empty?

    Crm::SubjectDecision.where(id: sugestoes.map(&:first)).update_all(state: 'expired', updated_at: @contact.relacao_marcada_em) # rubocop:disable Rails/SkipsModelValidations
    Conversation.where(id: sugestoes.map(&:last).uniq).to_a
  end

  # As que esta marca encerrou voltam a esperar, e as conversas delas voltam na resposta. Uma sugestão por conversa, a mais
  # nova: se outra veio depois da marca, nenhuma destas volta.
  def devolver_sugestoes
    marca = @contact.relacao_marcada_em
    trocadas = decisoes.where(state: JA_SUGERIDA).where.not(updated_at: ..marca).select(:conversation_id)
    voltam = decisoes.where(state: 'expired', updated_at: marca).where.not(conversation_id: trocadas)
                     .includes(:conversation, :pipeline, :card).order(id: :desc).lock.to_a.uniq(&:conversation_id)
                     .select { |sugestao| ainda_vale?(sugestao) }

    Crm::SubjectDecision.where(id: voltam.map(&:id)).update_all(state: 'suggested', updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    voltam.map(&:conversation)
  end

  # O funil que saiu da caixa enquanto o contato estava marcado teria expirado a sugestão (Crm::Caixas::Gravador). Voltar a
  # um assunto não tem funil.
  def ainda_vale?(sugestao)
    funil = sugestao.pipeline
    na_caixa = funil.nil? || funil.pipeline_inboxes.exists?(inbox_id: sugestao.conversation.inbox_id)
    na_caixa && Crm::Subjects::SuggestionResponder.applicable?(sugestao)
  end

  def decisoes
    Crm::SubjectDecision.where(account_id: @contact.account_id, conversation_id: conversas_do_contato)
  end

  def conversas_do_contato
    Conversation.where(account_id: @contact.account_id, contact_id: @contact.id).select(:id)
  end

  # Em lotes do tamanho que o BulkAction aceita: contato com muitos cards abertos não fica pela metade.
  def arquivar
    ids = self.class.arquivaveis(contact: @contact, user: @user, account_user: @account_user).map(&:id)
    ids.each_slice(Crm::Cards::BulkAction::MAX_IDS).with_object({ updated: [], failed: [] }) do |lote, soma|
      resultado = Crm::Cards::BulkAction.new(account: @contact.account, user: @user, account_user: @account_user,
                                             ids: lote, action: 'delete').perform
      soma[:updated].concat(resultado[:updated])
      soma[:failed].concat(resultado[:failed])
    end
  end
end
