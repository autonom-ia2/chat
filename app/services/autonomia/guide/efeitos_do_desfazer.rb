# O que o desfazer do Guia precisa refazer fora das linhas que devolveu (#4085). Ele grava sem callback, então o que a
# plataforma faria sozinha ao mudar o registro é feito aqui, depois da transação:
#
# - etiqueta que volta ao nome antigo: as conversas e os contatos dela voltam junto, por job;
# - empresa que volta ao nome antigo: o nome copiado nos contatos dela;
# - etiqueta posta ou tirada de uma conversa: a cópia que a conversa guarda para a lista;
# - etiqueta, caixa, time ou resposta pronta: o painel aberto relê a lista que ele guarda.
class Autonomia::Guide::EfeitosDoDesfazer
  # A troca do nome que o Guia fez pode ainda estar andando, em job, quando a pessoa desfaz: a segunda passada pega o
  # que ela renomeou depois da primeira.
  SEGUNDA_PASSADA = 10.minutes

  def initialize(account, user)
    @account = account
    @user = user
    @conversas = Set.new
    @etiquetas = Hash.new { |nomes, id| nomes[id] = Set.new }
    @empresas = Set.new
    @listas = Set.new
  end

  def anotar(mudanca)
    dados = mudanca.antes.merge(mudanca.depois)
    case mudanca.record_type
    when 'ActsAsTaggableOn::Tagging' then @conversas << dados['taggable_id'] if dados['taggable_type'] == 'Conversation'
    when 'Label' then @etiquetas[mudanca.record_id] << dados['title'] if renomeou?(mudanca, 'title')
    when 'Company' then @empresas << mudanca.record_id if renomeou?(mudanca, 'name')
    end
    classe = mudanca.record_type.safe_constantize
    @listas << classe.name.underscore if classe && classe <= ::AccountCacheRevalidator
    ::Autonomia::Guide::AcessoNaAuditoria.registrar(mudanca, account: @account, user: @user) if ChatwootApp.enterprise?
  end

  def aplicar
    refazer_copia_das_etiquetas
    @etiquetas.each { |id, nomes| devolver_nome(::Label.find_by(id: id, account_id: @account.id), nomes) }
    @empresas.each { |id| ::Companies::SyncContactNamesJob.perform_later(company_id: id) }
    @listas.each { |lista| @account.update_cache_key(lista) }
  end

  private

  def renomeou?(mudanca, coluna) = mudanca.operacao == 'update' && mudanca.antes.key?(coluna)

  def devolver_nome(etiqueta, nomes)
    return if etiqueta.nil?

    (nomes - [etiqueta.title]).each do |nome|
      ::Autonomia::Guide::DevolverNomeDaEtiquetaJob.perform_later(@account.id, etiqueta.id, nome)
      ::Autonomia::Guide::DevolverNomeDaEtiquetaJob.set(wait: SEGUNDA_PASSADA).perform_later(@account.id, etiqueta.id, nome)
    end
  end

  # Sem callback, como `Labels::DestroyService`: é a cópia, não uma mudança na conversa.
  def refazer_copia_das_etiquetas
    return if @conversas.empty?

    @account.conversations.where(id: @conversas.to_a).find_each do |conversa|
      nomes = conversa.labels.pluck(:name).join("#{ActsAsTaggableOn.delimiter} ")
      conversa.update_columns(cached_label_list: nomes) # rubocop:disable Rails/SkipsModelValidations
    end
    ::Conversations::UnreadCounts::FilteredCountInvalidator.new(@account).conversation_changed!
  end
end
