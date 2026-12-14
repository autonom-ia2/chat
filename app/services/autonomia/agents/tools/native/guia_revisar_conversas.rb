# O Guia lendo conversas em lote (#3158, B8b): "revise as conversas com nota 1 e 2 desta semana e diga os motivos".
#
# `comecar` escolhe as conversas (`Revisoes::Selecao`, com a permissão de quem pergunta), cria a revisão e solta o
# `RevisaoJob`; o cartão do Guia mostra o andamento e, no fim, os motivos agrupados. Até 300 por vez; acima disso o
# cartão oferece ler as que faltam.
#
# `parar`: a pessoa para a revisão escrevendo no Guia, e quem decide é a IA (#3143), sem botão nem lista de palavras.
# Enquanto uma revisão anda, a pergunta leva o aviso dela (`Guide::Chat#bloco_revisao`).
#
# Cada conversa lida é uma chamada de IA paga pela conta (feature `guia_revisao` na Gestão IA). Sem teto e sem pedir
# confirmação, por decisão do Rodrigo em 23/11: o uso é do cliente e o gasto fica visível.
class Autonomia::Agents::Tools::Native::GuiaRevisarConversas < Autonomia::Agents::Tools::Native::Base
  REVISAO = ::Autonomia::Guide::Revisao
  SELECAO = ::Autonomia::Guide::Revisoes::Selecao
  ACOES = %w[comecar parar].freeze

  class << self
    # Não muda nada da conta: só lê conversas.
    def escreve? = false

    def slug
      'revisar_conversas'
    end

    def args_registraveis
      %w[acao de ate notas status]
    end

    def description
      'Lê o conteúdo de várias conversas com IA, uma por uma, e agrupa os porquês (motivos de nota baixa, ' \
        'reclamações). Só quando pedirem o porquê ou os motivos. Para listar ou contar conversas, use ler_da_conta ' \
        'ou relatorio_de_atendimento; para mudar registros, planejar_tarefa. Até 300 por vez; o painel mostra o ' \
        'andamento. acao parar: quando pedirem para parar a revisão em andamento.'
    end

    def params
      [
        { 'name' => 'acao', 'type' => 'string', 'enum' => ACOES, 'required' => false, 'description' => 'Sem valor, comecar.' },
        { 'name' => 'titulo', 'type' => 'string', 'required' => false,
          'description' => 'O que está sendo revisado, em até 6 palavras. Ex.: "Revisão das notas 1 e 2".' },
        { 'name' => 'pedido', 'type' => 'string', 'required' => false,
          'description' => 'O que a pessoa quer saber de cada conversa, com as palavras dela.' },
        { 'name' => 'de', 'type' => 'string', 'required' => false, 'description' => 'Primeiro dia, AAAA-MM-DD.' },
        { 'name' => 'ate', 'type' => 'string', 'required' => false, 'description' => 'Último dia, incluído, AAAA-MM-DD.' },
        { 'name' => 'notas', 'type' => 'array', 'items' => { 'type' => 'integer' }, 'required' => false,
          'description' => 'Só conversas com estas notas de satisfação (1 a 5). Aí o período vale para a data da nota.' },
        { 'name' => 'etiqueta', 'type' => 'string', 'required' => false, 'description' => 'O nome lido da etiqueta.' },
        { 'name' => 'caixa_id', 'type' => 'string', 'required' => false, 'description' => 'O id lido da caixa.' },
        { 'name' => 'agente_id', 'type' => 'string', 'required' => false, 'description' => 'O id lido de quem atende.' },
        { 'name' => 'status', 'type' => 'string', 'enum' => SELECAO::STATUS, 'required' => false }
      ]
    end
  end

  def call
    return recusa_sem_contexto if @operador.nil? || @operador.user.nil?

    @params['acao'].to_s == 'parar' ? parar : comecar
  rescue SELECAO::Recusado => e
    e.message
  rescue ActiveRecord::RecordNotUnique
    # Dois pedidos seguidos: o índice único deixa só uma revisão andando por pessoa.
    'Já há uma revisão em andamento. Ela precisa terminar ou parar antes de outra.'
  rescue StandardError => e
    Rails.logger.warn("[autonomia][guide][revisao] account=#{@operador&.account&.id} #{e.class}")
    'Não consegui começar a revisão agora.'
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
    "Achei #{ids.size} conversas (#{periodo(selecao)}). Comecei a ler #{revisao.ate}; o painel mostra o andamento e o " \
      'resultado. Diga à pessoa quantas achou e o período que você entendeu; não invente motivos agora.'
  end

  # Savepoint: o índice único (uma andando por pessoa) recusando não estraga a transação de quem chamou.
  def criar(selecao, ids)
    REVISAO.transaction(requires_new: true) { gravar(selecao, ids) }
  end

  def gravar(selecao, ids)
    REVISAO.create!(account: @operador.account, user: @operador.user, turno_id: @operador.turno_id, status: REVISAO::NA_FILA,
                    titulo: @params['titulo'].to_s.squish.first(80).presence || 'Revisão de conversas',
                    pedido: @params['pedido'].to_s.squish.first(1_000).presence || 'Por que cada conversa teve esse resultado.',
                    selecao: selecao.selecao, ids: ids, limite: REVISAO::POR_VEZ, batimento_em: Time.current)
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

  # Antes de criar a revisão: sem a IA da conta, nenhuma conversa abriria, e o Guia não pode dizer "comecei".
  def sem_ia
    'Não dá para revisar agora: a IA da conta está desligada. Quem é administrador liga em Configurações › ' \
      'Integrações › IA da conta. Diga isso à pessoa e que, depois, é só pedir de novo.'
  end

  def nenhuma(selecao)
    "Nenhuma conversa atende a este pedido (#{periodo(selecao)}, filtro usado: #{selecao.selecao.except('de', 'ate').to_json}). " \
      'Diga à pessoa o período e o filtro que você usou e ofereça olhar um período maior.'
  end

  def periodo(selecao)
    "#{selecao.de.strftime('%d/%m')} a #{selecao.ate.strftime('%d/%m')}"
  end

  def recusa_sem_contexto
    'Não consigo revisar conversas agora porque não sei quem está perguntando.'
  end
end
