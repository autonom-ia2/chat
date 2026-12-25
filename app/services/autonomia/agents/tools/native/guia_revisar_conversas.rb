# O Guia lendo conversas em lote (#3158, B8b): "revise as conversas com nota 1 e 2 desta semana e diga os motivos".
#
# `comecar` escolhe as conversas (`Revisoes::Selecao`, com a permissão de quem pergunta), cria a revisão e solta o
# `RevisaoJob`; o cartão do Guia mostra o andamento e, no fim, os motivos agrupados. Lê todas as escolhidas, cada uma
# inteira (#4082).
#
# O grupo é qualquer um que uma leitura separa (`Revisoes::Grupo`), e a pergunta, a que a pessoa fez. Quando termina, o Guia
# responde sozinho, na mesma conversa (`Revisoes::Conclusao`).
#
# `ler`: os motivos já achados, para o Guia responder com eles e continuar o assunto. Sem isso, só o cartão sabia.
#
# `parar`: a pessoa para a revisão escrevendo no Guia, e quem decide é a IA (#3143), sem botão nem lista de palavras.
# Enquanto uma revisão anda, a pergunta leva o aviso dela (`Guide::Chat#bloco_revisao`).
#
# `apagar`: a revisão some sozinha em 30 dias (`LimparRevisoesJob`); quem quiser antes pede ao Guia (#4085). Só as da
# própria pessoa. Com mais de uma, a ferramenta devolve a lista e a IA diz qual, ou todas.
#
# Cada conversa lida é uma chamada de IA paga pela conta (feature `guia_revisao` na Gestão IA). Sem teto e sem pedir
# confirmação, por decisão do Rodrigo em 23/11: o uso é do cliente e o gasto fica visível.
class Autonomia::Agents::Tools::Native::GuiaRevisarConversas < Autonomia::Agents::Tools::Native::Base
  REVISAO = ::Autonomia::Guide::Revisao
  SELECAO = ::Autonomia::Guide::Revisoes::Selecao
  SEMAFORO = ::Autonomia::Guide::Revisoes::Semaforo
  VENDAS = ::Autonomia::Guide::Revisoes::Vendas
  ACOES = %w[comecar ler parar apagar].freeze
  TODAS = 'todas'.freeze
  DA_REVISAO_GUARDADA = [
    { 'name' => 'acao', 'type' => 'string', 'enum' => ACOES, 'required' => false, 'description' => 'Sem valor, comecar.' },
    { 'name' => 'revisao', 'type' => 'string', 'required' => false,
      'description' => 'Com acao ler ou apagar: o id da revisão. Sem valor, a última (ler) ou a única que houver (apagar). ' \
                       '"todas" só para apagar.' },
    { 'name' => 'parte', 'type' => 'string', 'required' => false,
      'description' => 'Com acao ler: qual parte, quando a resposta diz que veio em partes.' }
  ].freeze
  DE_QUALQUER_GRUPO = [
    { 'name' => 'grupo', 'type' => 'string', 'required' => false,
      'description' => 'Qualquer grupo que uma leitura separa, como objeto JSON com o recurso e os parametros de ler_da_conta. Sem ' \
                       'resposta: {"recurso":"conversations","parametros":{"conversation_type":"unattended","status":"all"}}. De um ' \
                       'vendedor: {"recurso":"crm/cards","parametros":{"owner_id":"7","result":"lost"}}. De um anúncio: crm/cards com ' \
                       'campaign_source_ids. O filtro avançado da tela é "conversations/filter", com {"payload":[...]}.' },
    { 'name' => 'conversas', 'type' => 'array', 'items' => 'integer', 'required' => false,
      'description' => 'Os números das conversas, quando você já as leu e escolheu.' },
    { 'name' => 'de', 'type' => 'string', 'required' => false,
      'description' => 'Primeiro dia, AAAA-MM-DD. Sem notas nem vendas, vale o dia em que a conversa começou. Com grupo ou conversas, ' \
                       'o período é opcional.' },
    { 'name' => 'ate', 'type' => 'string', 'required' => false, 'description' => 'Último dia, incluído, AAAA-MM-DD.' }
  ].freeze

  class << self
    # Não muda nada da conta: só lê conversas.
    def escreve? = false

    def slug
      'revisar_conversas'
    end

    def max_saida = ::Autonomia::Agents::Tools::Native::GuiaLeitura::MAX_SAIDA

    def args_registraveis
      %w[acao de ate notas vendas status parte]
    end

    def description
      'Lê com IA conversas inteiras, uma por uma, quantas forem, e responde a uma pergunta sobre todas: por que perdemos, do que ' \
        'reclamam, como o vendedor atende. Leva minutos, em segundo plano; no fim, você volta sozinho com a resposta. Serve para muitas: ' \
        'poucas conversas cabem na própria resposta e vêm mais rápido com ler_da_conta, várias na mesma ida, como contar e ' \
        'listar. acao: ler o que já foi achado, com o nome do cliente já ' \
        'em link para a conversa e, quando há, a frase que mostra o motivo; parar; apagar.'
    end

    def params
      [
        *DA_REVISAO_GUARDADA,
        { 'name' => 'titulo', 'type' => 'string', 'required' => false,
          'description' => 'O que está sendo revisado, em até 6 palavras. Ex.: "Revisão das notas 1 e 2".' },
        { 'name' => 'pedido', 'type' => 'string', 'required' => false,
          'description' => 'O que a pessoa quer saber de cada conversa, com as palavras dela.' },
        *DE_QUALQUER_GRUPO,
        { 'name' => 'notas', 'type' => 'array', 'items' => 'integer', 'required' => false,
          'description' => 'Só conversas com estas notas de satisfação (1 a 5). Aí o período vale para a data da nota.' },
        { 'name' => 'vendas', 'type' => 'string', 'enum' => VENDAS::DESFECHOS.keys, 'required' => false,
          'description' => 'Só conversas de vendas perdidas ou ganhas no funil. Aí o período vale para o dia em que a venda fechou.' },
        { 'name' => 'etiqueta', 'type' => 'string', 'required' => false, 'description' => 'O nome lido da etiqueta.' },
        { 'name' => 'caixa_id', 'type' => 'string', 'required' => false, 'description' => 'O id lido da caixa.' },
        { 'name' => 'agente_id', 'type' => 'string', 'required' => false, 'description' => 'O id lido de quem atende.' },
        { 'name' => 'status', 'type' => 'string', 'enum' => SELECAO::STATUS, 'required' => false }
      ]
    end
  end

  def call
    return recusa_sem_contexto if @operador.nil? || @operador.user.nil?

    send(@params['acao'].presence_in(ACOES) || 'comecar')
  rescue SELECAO::Recusado => e
    e.message
  rescue ActiveRecord::RecordNotUnique
    # Dois pedidos seguidos: o índice único deixa só uma revisão andando por pessoa.
    'Já há uma revisão em andamento. Ela precisa terminar ou parar antes de outra.'
  rescue StandardError => e
    Rails.logger.warn("[autonomia][guide][revisao] account=#{@operador&.account&.id} #{e.class}")
    'Não consegui fazer isso com a revisão agora.'
  end

  private

  def comecar
    andando = REVISAO.de(@operador.account, @operador.user).andando.last
    return "Já há uma revisão em andamento: #{andando.resumo}. Ela precisa terminar ou parar antes de outra." if andando

    return sem_ia unless ::Crm::Ai::CredentialResolver.new(account: @operador.account).configured?

    selecao = SELECAO.new(account: @operador.account, user: @operador.user, params: @params)
    ids = selecao.ids
    return nenhuma(selecao) if ids.empty?

    revisao = criar(selecao, ids)
    # O cartão antes do job: se o enfileiramento falhar, a revisão fica na tela e o vigia a retoma. Por isso a falha
    # aqui não vira "não consegui começar": a revisão começou, e a pessoa pediria outra.
    @operador.revisao_iniciada(revisao)
    enfileirar(revisao)
    "Achei #{quantas(selecao)} (#{selecao.periodo}). Comecei a ler #{revisao.ate}, e o painel mostra o andamento. Nenhum motivo foi " \
      "lido ainda. #{'Quando a leitura terminar, você volta nesta conversa com a resposta, sem a pessoa pedir.' if revisao.turno_id}"
  end

  # A venda sem conversa não tem o que ler: ela é dita, para a conta fechar com a do funil.
  def quantas(selecao)
    achadas = "#{selecao.total} conversas"
    achadas += ', e comecei pelas mais novas' if selecao.total > selecao.ids.size
    achadas += ', e o grupo tem outras depois destas' if selecao.incompleta?
    return achadas unless selecao.so_vendas?

    total = selecao.vendas.total
    sem = total - selecao.vendas.com_conversa(selecao.ids)
    achadas += " de #{total} vendas"
    sem.positive? ? "#{achadas}; #{sem} sem conversa que esta pessoa veja: delas existe o motivo registrado no card" : achadas
  end

  def ler
    minhas = REVISAO.de(@operador.account, @operador.user)
    revisao = qual ? minhas.find_by(id: qual) : minhas.order(:id).last
    return 'Não há revisão guardada desta pessoa.' if revisao.nil?

    lido = revisao.para_o_guia(::Autonomia::Guide::Revisoes::Visiveis.de(revisao))
    texto = ::Autonomia::Guide::EmPartes.new(lido, teto: ::Autonomia::Agents::Tools::Native::GuiaLeitura::TETO).texto(@params['parte'])
    # Os números das conversas valem como lidos (#590), e a resposta se apoia na conta (#593).
    @operador.lido(texto)
    texto
  end

  # Savepoint: o índice único (uma andando por pessoa) recusando não estraga a transação de quem chamou.
  def criar(selecao, ids)
    REVISAO.transaction(requires_new: true) { gravar(selecao, ids) }
  end

  def gravar(selecao, ids)
    REVISAO.create!(account: @operador.account, user: @operador.user, turno_id: @operador.turno_id, status: REVISAO::NA_FILA,
                    titulo: @params['titulo'].to_s.squish.first(80).presence || 'Revisão de conversas',
                    pedido: @params['pedido'].to_s.squish.first(1_000).presence || 'Por que cada conversa teve esse resultado.',
                    selecao: selecao.selecao.merge(o_que_ficou(selecao)), ids: ids, limite: REVISAO::POR_VEZ, batimento_em: Time.current)
  end

  # O grupo que não coube inteiro fica escrito na revisão: a resposta do fim é sobre a parte lida (`Revisoes::Conclusao`).
  def o_que_ficou(selecao)
    { 'conversas_no_grupo' => (selecao.total if selecao.total > selecao.ids.size), 'grupo_tem_outras' => selecao.incompleta?.presence }.compact
  end

  def enfileirar(revisao)
    ::Autonomia::Guide::RevisaoJob.perform_later(revisao.id)
  rescue StandardError => e
    Rails.logger.warn("[autonomia][guide][revisao] revisao=#{revisao.id} enfileirar #{e.class}; o vigia retoma")
  end

  def parar
    revisao = REVISAO.de(@operador.account, @operador.user).andando.last
    return 'Não há revisão em andamento.' if revisao.nil?
    return "A revisão já tinha terminado: #{revisao.resumo}." unless revisao.parar!

    # A vaga fica com o job: ele a devolve quando a conversa que está lendo agora terminar.
    "Parei a revisão: #{revisao.resumo}. Os motivos até aqui aparecem no painel."
  end

  # As revisões são lidas uma vez só: a que começar em outra aba depois disso não entra na conta.
  def apagar
    minhas = REVISAO.de(@operador.account, @operador.user).order(id: :desc).to_a
    return 'Não há revisão guardada desta pessoa.' if minhas.empty?

    return listar(minhas) if qual.nil? && minhas.many?

    escolhidas = as_pedidas(minhas)
    return "Não achei essa revisão. #{listar(minhas)}" if escolhidas.empty?

    escolhidas.each { |revisao| apagar_uma(revisao) }
    "Apaguei #{escolhidas.map { |revisao| identificar(revisao) }.join('; ')}. Não dá para trazer de volta; as conversas continuam como estavam."
  end

  def as_pedidas(minhas) = [nil, TODAS].include?(qual) ? minhas : minhas.select { |revisao| revisao.id.to_s == qual }

  # O id da revisão que a IA disse.
  def qual = @params['revisao'].to_s.strip.presence

  # A vaga é devolvida aqui: apagada entre um lote e outro, o job não acha mais a revisão para devolver.
  def apagar_uma(revisao)
    revisao.delete
    SEMAFORO.sair(revisao)
  end

  def listar(minhas)
    itens = minhas.map { |revisao| "id #{revisao.id}: #{identificar(revisao)}" }
    "Revisões guardadas: #{itens.join('; ')}. Chame de novo com o id da que a pessoa quer apagar, ou \"todas\"; na dúvida, pergunte qual."
  end

  def identificar(revisao)
    dia = revisao.created_at.in_time_zone(Filters::DateFilterHelper.fuso_da_conta(@operador.account))
    "\"#{revisao.titulo}\", de #{dia.strftime('%d/%m')}"
  end

  # Antes de criar a revisão: sem a IA da conta, nenhuma conversa abriria, e o Guia não pode dizer "comecei".
  def sem_ia
    'Não dá para revisar agora: a IA da conta está desligada. Quem é administrador liga em Configurações › ' \
      'Integrações › IA da conta.'
  end

  def nenhuma(selecao)
    "Nenhuma conversa atende a este pedido (#{selecao.periodo}, filtro usado: #{selecao.selecao.except('de', 'ate').to_json})." \
      "#{so_no_card(selecao)}#{' O grupo tem outras conversas, que ainda não olhei.' if selecao.incompleta?}"
  end

  # Vendas fechadas sem conversa: o motivo registrado está no card, e o Guia responde por ele.
  def so_no_card(selecao)
    total = selecao.vendas&.total.to_i
    " Existem #{total} vendas no período, sem conversa que atenda a isto: o motivo registrado está em crm/cards." if total.positive?
  end

  def recusa_sem_contexto
    'Não consigo revisar conversas agora porque não sei quem está perguntando.'
  end
end
