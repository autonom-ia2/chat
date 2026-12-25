# Para quem a campanha vai, com quantas pessoas podem receber. A mesma regra do envio, sem gravar nada.
module Autonomia::Guide::CartaoDaCampanha::Publico
  TODOS = ::Autonomia::Automacao::CampanhaSemEtiquetas::TODOS
  FORA = ::Autonomia::Automacao::CampanhaSemEtiquetas::TIPO

  # O WhatsApp API aceita o público como texto JSON; o que não se lê é público vazio, como no envio.
  def self.em_lista(publico)
    Array.wrap(publico.is_a?(String) ? JSON.parse(publico) : publico).grep(Hash).map(&:with_indifferent_access)
  rescue JSON::ParserError
    []
  end

  # As etiquetas, ou a lista importada, de um pedido ou de uma campanha: [tipo, ids]. nil quando não dá para comparar.
  def self.escolhido(publico, lista = nil)
    return comparavel('lista', [lista]) if lista.present?

    itens = em_lista(publico)
    comparavel('etiqueta', itens.pluck(:id)) if itens.any? && itens.all? { |item| item[:type] == 'Label' }
  end

  def self.comparavel(tipo, ids)
    ids = ids.map { |id| Integer(id.to_s, 10, exception: false) }
    [tipo, ids] if ids.all?
  end

  # Os dois são conhecidos e não têm nada em comum. Lista com etiqueta não se compara: pode ser a mesma gente.
  def self.outro?(este, outro)
    este.present? && outro.present? && este.first == outro.first && !este.last.intersect?(outro.last)
  end

  # Há público escolhido, mas hoje ninguém nele receberia.
  def vazio? = @vazio.present?

  # Quantas pessoas vão receber, depois de lido o público, e quais, quando é uma etiqueta ou um público só; se a conta falhou,
  # quem são. nil quando não dá para saber.
  attr_reader :pessoas

  def alcance = (texto('alcance', pessoas: pessoas) if envia? && sai?)

  private

  # O público escolhido por etiqueta. O número é o de agora: o público é lido no envio. `caixa` é a do WhatsApp Oficial,
  # que também aceita "todos os contatos" e etiquetas de fora (as campanhas da Automação).
  def pelas_etiquetas(publico, caixa: nil)
    itens = itens_do(publico, caixa)
    dentro = titulos(itens, 'Label')
    todos = itens.any? { |item| item[:type] == TODOS }
    return ninguem_escolhido unless todos || dentro.any?

    fora = titulos(itens, FORA)
    total = contar { quantas_recebem(escolhidos(dentro, fora, todos), caixa) }
    return sem_conta(menos(sem_numero(dentro, todos), fora)) if total.nil?

    menos(quem_recebe(dentro, todos, total), fora)
  end

  # A conta que falhou ou demorou demais é nil, e nunca zero: o cartão segue, com quem recebe no lugar do número.
  def contar
    yield
  rescue ActiveRecord::ActiveRecordError => e
    Rails.logger.warn("[autonomia][guide][campanha] account=#{@account.id} sem a conta de pessoas: #{e.class}")
    nil
  end

  # nil ao mandar: o cartão pede o público em vez de mostrar o resto.
  def ninguem_escolhido = (ninguem unless envia?)

  # A linha diz o fato; o que fazer vai no fim do cartão (`vazio?`).
  def ninguem(quem = nil, **valores)
    @vazio = true
    texto(['ninguem', quem || 'por_enquanto'].join('_'), **valores)
  end

  def menos(quem, fora) = fora.empty? || vazio? ? quem : "#{quem}, #{texto('menos', nomes: entre_aspas(fora))}"

  def itens_do(publico, caixa)
    itens = ::Autonomia::Guide::CartaoDaCampanha::Publico.em_lista(publico)
    caixa ? itens : itens.select { |item| item[:type] == 'Label' }
  end

  def quem_recebe(dentro, todos, total)
    etiquetas = { count: dentro.size, nomes: entre_aspas(dentro) }
    return ninguem(('com_etiqueta' unless todos), **etiquetas) if total.zero?

    return texto('todos', pessoas: ate(total)) if todos

    quem = texto('etiquetas', **etiquetas, pessoas: ate(total))
    dentro.one? ? @pessoas = quem : quem
  end

  def sem_numero(dentro, todos)
    todos ? texto('sem_conta.todos') : texto('sem_conta.etiquetas', count: dentro.size, nomes: entre_aspas(dentro))
  end

  # A frase diz quem recebe, e a linha explica por que falta o número: ninguém manda sem ver para quem.
  def sem_conta(quem) = texto('sem_conta.linha', quem: @pessoas = quem)

  def titulos(itens, tipo)
    ids = itens.filter_map { |item| item[:id] if item[:type] == tipo }
    @account.labels.where(id: ids).order(:title).pluck(:title)
  end

  def entre_aspas(nomes)
    nomes.map { |nome| "\"#{nome}\"" }.to_sentence(two_words_connector: texto('ou'), last_word_connector: texto('ou'))
  end

  def escolhidos(dentro, fora, todos)
    contatos = todos ? @account.contacts : @account.contacts.tagged_with(dentro, any: true)
    fora.empty? ? contatos : contatos.where.not(id: @account.contacts.tagged_with(fora, any: true).reselect(:id))
  end

  # Sem quem recusou, está bloqueado ou não tem para onde mandar.
  def quantas_recebem(contatos, caixa)
    alcancaveis = contatos.campaign_reachable
    com_telefone = alcancaveis.where.not(phone_number: [nil, '']).distinct.count(:id)
    caixa ? com_telefone + so_pelo_whatsapp(alcancaveis, caixa) : com_telefone
  end

  # O WhatsApp Oficial também manda para quem não tem telefone e tem uma só identidade do WhatsApp nesta caixa.
  def so_pelo_whatsapp(alcancaveis, caixa)
    sem_telefone = alcancaveis.where(phone_number: [nil, '']).reselect(:id)
    ligados = caixa.contact_inboxes.where(contact_id: sem_telefone).pluck(:contact_id, :source_id)
    identidades = ligados.select { |_, id| id.to_s.delete_prefix('whatsapp:').match?(RegexHelper::WHATSAPP_BSUID_REGEX) }
    identidades.group_by(&:first).count { |_, da_pessoa| da_pessoa.one? }
  end

  # O público salvo e quantas pessoas ele tem no canal, contadas quando ele foi salvo. Sem o canal não há conta: vai só o
  # nome, e nunca "ninguém".
  def pelo_publico(publico, canal)
    return if publico.nil?

    nome = publico.name.presence || publico.campaign_name
    total = quantos_no(publico, canal) if canal
    return ninguem('do_publico', nome: nome) if total&.zero?

    total ? @pessoas = texto('publico', nome: nome, pessoas: ate(total)) : nome
  end

  def quantos_no(publico, canal) = contados_no(publico, canal) || importados(publico, canal)

  # Com o canal desligado no público, a plataforma não manda para ninguém dele, mesmo com contatos contados.
  def contados_no(publico, canal)
    do_canal = publico.channels.to_h[canal].to_h
    publico.audience? && do_canal['enabled'] != true ? 0 : do_canal['count']
  end

  # A lista antiga não tem a conta por canal: vale quantos contatos entraram, como a plataforma confere ao criar.
  def importados(publico, canal) = (publico.imported_contacts_count unless publico.audience? || canal == 'email')

  def ate(total) = (@pessoas = texto('ate_pessoas', count: total, total: numero(total)))

  # "que ainda não receberam" só quando uma parte já recebeu: antes disso, parece que alguém vai receber de novo.
  def faltam(total, ja_saiu:)
    return sem_conta(texto(ja_saiu ? 'sem_conta.faltam' : 'sem_conta.lista')) if total.nil?
    return ninguem if total.zero?

    pessoas = ate(total)
    ja_saiu ? texto('faltam_pessoas', count: total, total: numero(total)) : pessoas
  end

  def numero(total) = ActiveSupport::NumberHelper.number_to_delimited(total, delimiter: texto('milhar'))
end
