# O que o desfazer do Guia precisa refazer fora das linhas que devolveu (#4085). Ele grava sem callback, então o que a
# plataforma faria sozinha ao mudar o registro é feito aqui, depois da transação:
#
# - etiqueta que volta ao nome antigo: as conversas e os contatos dela voltam junto, por job;
# - etiqueta apagada que volta: as conversas e os contatos que a usavam, por job;
# - empresa que volta ao nome antigo: o nome copiado nos contatos dela;
# - etiqueta posta ou tirada de uma conversa: a cópia que a conversa guarda para a lista;
# - etiqueta, caixa, time ou resposta pronta: o painel aberto relê a lista que ele guarda. Quem entra ou sai de uma caixa
#   ou de um time também muda a lista que vê, e a contagem de não lidas dele;
# - agente de IA que volta a ficar parado: as conversas que ele pegou nesse meio-tempo vão para a equipe, como ao pausar;
# - retorno que o Guia marcou e saiu: a data do próximo retorno no card;
# - "Este contato é" desfeito: as sugestões de card acompanham a relação que voltou, como na tela.
class Autonomia::Guide::EfeitosDoDesfazer
  # A troca do nome que o Guia fez pode ainda estar andando, em job, quando a pessoa desfaz: a segunda passada pega o
  # que ela renomeou depois da primeira.
  SEGUNDA_PASSADA = 10.minutes
  # O lote que a plataforma estava tirando na hora do desfazer. Curta: quem tirar a etiqueta depois não a vê voltar.
  SOBRA_DA_APAGADA = 30.seconds
  LISTA_DO_MEMBRO = { 'InboxMember' => 'inbox', 'TeamMember' => 'team' }.freeze

  def initialize(account, user)
    @account = account
    @user = user
    @conversas = Set.new
    @trocas = []
    @apagadas = []
    @empresas = Set.new
    @listas = Set.new
    @membros = Set.new
    @agentes = Set.new
    @cards = Set.new
    @marcas = Hash.new { |marcas, contato| marcas[contato] = [] }
  end

  def anotar(mudanca)
    dados = mudanca.antes.merge(mudanca.depois)
    anotar_copias(mudanca, dados)
    anotar_marca(mudanca) if mudanca.record_type == 'Contact'
    @cards << dados['card_id'] if mudanca.record_type == 'Crm::FollowUp'
    @listas << lista_do_painel(mudanca.record_type)
    @membros << dados['user_id'] if LISTA_DO_MEMBRO.key?(mudanca.record_type)
    ::Autonomia::Guide::AcessoNaAuditoria.registrar(mudanca, account: @account, user: @user) if ChatwootApp.enterprise?
  end

  def aplicar
    refazer_copia_das_etiquetas
    devolver_nomes if @trocas.any?
    devolver_apagadas
    acertar_quem_atende
    acertar_sugestoes
    @account.crm_cards.where(id: @cards.to_a).find_each { |card| ::Crm::FollowUps::CardNextDueUpdater.update(card, validar: false) }
    @empresas.each { |id| ::Companies::SyncContactNamesJob.perform_later(company_id: id) }
    ::Conversations::UnreadCounts::FilteredCountInvalidator.new(@account).users_visibility_changed!(user_ids: @membros.to_a)
    @listas.compact.each { |lista| @account.update_cache_key(lista) }
  end

  private

  def anotar_copias(mudanca, dados)
    case mudanca.record_type
    when 'ActsAsTaggableOn::Tagging' then anotar_conversa(dados)
    when 'Label' then anotar_etiqueta(mudanca, dados)
    when 'Company' then @empresas << mudanca.record_id if mudou?(mudanca, 'name')
    when 'Autonomia::Agents::Agent' then @agentes << mudanca.record_id if mudou?(mudanca, 'enabled', 'status')
    end
  end

  def anotar_conversa(dados)
    @conversas << dados['taggable_id'] if dados['taggable_type'] == 'Conversation'
  end

  def anotar_etiqueta(mudanca, dados)
    @trocas << [mudanca.record_id, dados['title'], mudanca.antes['title']] if mudou?(mudanca, 'title')
    @apagadas << mudanca.id if mudanca.operacao == 'destroy'
  end

  def anotar_marca(mudanca)
    return unless mudou?(mudanca, 'relacao_marcada_em')

    marca = mudanca.depois['relacao_marcada_em']
    @marcas[mudanca.record_id] << (marca && ActiveSupport::TimeZone['UTC'].parse(marca))
  end

  # De volta ao funil, as que as marcas do Guia encerraram voltam a esperar; de volta para fora dele, as abertas se encerram.
  def acertar_sugestoes
    @account.contacts.where(id: @marcas.keys).find_each do |contato|
      sugestoes = ::Crm::Relacao::Sugestoes.new(contato)
      conversas = contato.with_lock do
        next sugestoes.encerrar if ::Crm::Relacao.fora_do_funil?(contato)

        @marcas[contato.id].compact.flat_map { |marca| sugestoes.devolver(marca) }
      end
      conversas.each { |conversa| ::Crm::Subjects::Notifier.notify(conversa) }
    end
  end

  # A lista que o painel guarda e que esta mudança altera, ou nil.
  def lista_do_painel(record_type)
    classe = record_type.safe_constantize
    return classe.name.underscore if classe && classe <= ::AccountCacheRevalidator

    LISTA_DO_MEMBRO[record_type]
  end

  def mudou?(mudanca, *colunas) = mudanca.operacao == 'update' && mudanca.antes.keys.intersect?(colunas)

  # O agente voltou por SQL, sem o callback que acerta o espelho dele em cada caixa (`Espelhos#sync_mirror_bots`). Sem
  # isto, a conversa ficaria com um agente parado, que não responde.
  def acertar_quem_atende
    ::Autonomia::Agents::AgentInbox.kept.where(account_id: @account.id, autonomia_agent_id: @agentes.to_a).includes(:agent).find_each do |vinculo|
      vinculo.sync_mirror!(operating: vinculo.agent.operating?)
    end
  end

  def devolver_apagadas
    @apagadas.each do |mudanca_id|
      ::Autonomia::Guide::DevolverEtiquetaJob.perform_later(@account.id, mudanca_id)
      ::Autonomia::Guide::DevolverEtiquetaJob.set(wait: SOBRA_DA_APAGADA).perform_later(@account.id, mudanca_id)
    end
  end

  def devolver_nomes
    ::Autonomia::Guide::DevolverNomeDaEtiquetaJob.perform_later(@account.id, @trocas)
    ::Autonomia::Guide::DevolverNomeDaEtiquetaJob.set(wait: SEGUNDA_PASSADA).perform_later(@account.id, @trocas, segunda: true)
  end

  def refazer_copia_das_etiquetas = ::Autonomia::Guide::CopiaDasEtiquetas.refazer(@account, @conversas.to_a)
end
