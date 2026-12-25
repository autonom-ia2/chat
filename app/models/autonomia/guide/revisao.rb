# Uma revisão de conversas em lote do Guia (#3158, B8b): "revise as conversas com nota 1 e 2 desta semana e diga
# os motivos".
#
# A ferramenta `revisar_conversas` escolhe as conversas (`Revisoes::Selecao`) e cria a revisão; o `RevisaoJob` lê
# uma por uma, com a IA da conta (`Revisoes::Revisor`), e guarda o motivo de cada uma. O cartão do Guia acompanha
# por `GET guide/revisoes/:id` e, no fim, mostra os motivos agrupados.
#
# Só lê: nada da conta muda. Por isso não tem amostra, pausa de segurança nem desfazer, como a `Tarefa`. Para parar,
# a pessoa escreve no Guia e a IA chama `revisar_conversas` com `acao: parar` (#3143): sem botão Parar.
class Autonomia::Guide::Revisao < ApplicationRecord
  self.table_name = 'autonomia_guide_reviews'

  # As conversas que entram numa revisão. Acima disso ela começa pelas mais novas, e o Guia diz quantas ficaram.
  MAX_IDS = 5_000
  # Lê todas as escolhidas, sem parar no meio para perguntar (#4082). Eram 300 por vez.
  POR_VEZ = MAX_IDS
  # Quanto tempo a revisão fica guardada: traz motivos tirados das conversas. O `LimparRevisoesJob` apaga depois.
  VALIDADE = 30.days
  # Categorias mostradas; o resto vira "Outros motivos".
  CATEGORIAS = 5

  NA_FILA = 'na_fila'.freeze
  RODANDO = 'rodando'.freeze
  CONCLUIDA = 'concluida'.freeze
  PARADA = 'parada'.freeze
  FALHOU = 'falhou'.freeze
  STATUS = [NA_FILA, RODANDO, CONCLUIDA, PARADA, FALHOU].freeze
  ANDANDO = [NA_FILA, RODANDO].freeze
  AVANCO = 'posicao = posicao + 1, lidas = lidas + ?, falhas = falhas + ?, resultados = resultados || ?::jsonb, ' \
           'custo = custo + ?, falhas_seguidas = ?, batimento_em = ?, updated_at = ?'.freeze

  # O que o cartão e o Guia recebem de cada conversa lida.
  DA_CONVERSA = %w[numero cliente motivo trecho mensagem disse].freeze

  belongs_to :account
  belongs_to :user
  belongs_to :turno, class_name: 'Autonomia::Guide::Turno', optional: true

  validates :status, inclusion: { in: STATUS }
  validates :titulo, :pedido, presence: true

  scope :de, ->(account, user) { where(account: account, user: user) }
  scope :andando, -> { where(status: ANDANDO) }
  scope :vencidas, -> { where(created_at: ...VALIDADE.ago).where.not(status: ANDANDO) }

  def andando?
    ANDANDO.include?(status)
  end

  def total
    ids.size
  end

  # Até onde ler agora: o limite, sem passar do total.
  def ate
    [limite, total].min
  end

  def proximo_id
    posicao < ate ? ids[posicao] : nil
  end

  # Muda de estado só se ainda estiver num dos estados de origem. Em SQL, de uma vez: o job e a pessoa (parar,
  # ler as que faltam) podem chegar juntos.
  def mudar!(origens, destino, **extra)
    mudou = self.class.where(id: id, status: Array(origens))
                .update_all(extra.merge(status: destino, updated_at: Time.current)) # rubocop:disable Rails/SkipsModelValidations
    reload
    mudou == 1
  end

  def parar!
    mudar!(ANDANDO, PARADA)
  end

  # "Ler as que faltam", a partir de onde parou. Só depois do fim da vez anterior, e só se a pessoa não
  # tiver outra revisão andando (índice único parcial).
  # A revisão que falhou (IA fora, chave desligada) continua a mesma vez, de onde parou, sem ler de novo nem cobrar
  # de novo o que já leu: é o "Continuar de onde parei" do cartão.
  def continuar!
    return false if posicao >= (status == FALHOU ? ate : total)

    # Savepoint: o índice recusando não pode estragar a transação de quem chamou.
    self.class.transaction(requires_new: true) { status == FALHOU ? retomar! : mudar!([CONCLUIDA, PARADA], NA_FILA, **mais_uma_vez) }
  rescue ActiveRecord::RecordNotUnique
    false
  end

  def retomar! = mudar!(FALHOU, NA_FILA, motivo: nil, falhas_seguidas: 0, batimento_em: Time.current)
  def mais_uma_vez = { limite: posicao + POR_VEZ, motivo: nil, falhas_seguidas: 0, batimento_em: Time.current }

  # Uma conversa a mais: lida (com o resultado) ou que não abriu (nil). Em SQL e só a partir da posição em que a
  # revisão está, rodando: uma segunda cadeia do job (trava vencida, vigia) não grava a mesma conversa duas vezes, e
  # a conversa que terminou depois de a pessoa parar não soma. `resultados` cresce no próprio banco.
  # `falhas_seguidas`: quantas vezes seguidas a IA falhou até esta conversa. Fica no banco porque um lote dura 20 s,
  # e a IA lenta (90 s por conversa) fecha um lote a cada conversa: contado só no lote, nunca chegaria a 5.
  # -> false quando não gravou.
  def avancar!(resultado, custo:, falhas_seguidas: 0)
    lida = resultado ? 1 : 0
    agora = Time.current
    mudou = self.class.where(id: id, status: RODANDO, posicao: posicao).update_all( # rubocop:disable Rails/SkipsModelValidations
      [AVANCO, lida, 1 - lida, (resultado ? [resultado] : []).to_json, custo.to_d, falhas_seguidas, agora, agora]
    )
    # Não gravou (parada, outra cadeia), mas a chamada foi paga: o gasto entra mesmo assim.
    self.class.where(id: id).update_all(['custo = custo + ?', custo.to_d]) if mudou.zero? && custo.to_d.positive? # rubocop:disable Rails/SkipsModelValidations
    reload
    mudou == 1
  end

  # O que a ferramenta devolve ao modelo e o aviso da revisão em andamento: só números.
  def resumo
    "#{lidas} de #{ate} lidas (#{total} escolhidas)#{" e #{falhas} não abriram" if falhas.positive?}"
  end

  # `visiveis`: as conversas que a dona ainda abre, com o nome do cliente (`Revisoes::Visiveis`; o controller confere a
  # permissão na hora). O motivo e o link de uma conversa que ela deixou de ver depois da leitura não aparecem. nil: todas.
  # Os motivos vão também enquanto lê: quem tocou em "ler as que faltam" não perde os das 300 que já leu.
  # `ocultas`: só quantas lidas ficaram de fora por permissão, sem conteúdo, para a conta do cartão fechar.
  def para_tela(visiveis: nil)
    { 'id' => id, 'status' => status, 'titulo' => titulo, 'de' => selecao['de'], 'ate' => selecao['ate'],
      'total' => total, 'limite' => ate, 'lidas' => lidas, 'falhas' => falhas, 'faltam' => total - posicao,
      'motivo' => motivo, 'categorias' => categorias(visiveis), 'ocultas' => resultados.size - lidos(visiveis).size,
      'conclusao' => (::Autonomia::Guide::Revisoes::Conclusao.new(self).pedido_na_tela if turno_id && status == CONCLUIDA) }
  end

  # Os motivos agrupados, do mais comum ao menos; acima de `CATEGORIAS`, o resto junto em "outros" (o rótulo é
  # da tela). Cada categoria leva as conversas dela, para a pessoa abrir.
  def categorias(visiveis = nil)
    grupos = self.grupos(visiveis)
    return grupos if grupos.size <= CATEGORIAS + 1

    grupos.first(CATEGORIAS) + [{ 'nome' => nil, 'outros' => true, 'conversas' => grupos.drop(CATEGORIAS).flat_map { |grupo| grupo['conversas'] } }]
  end

  # Todos os motivos, um grupo para cada categoria.
  def grupos(visiveis = nil)
    lidos(visiveis).group_by { |resultado| resultado['categoria'] }
                   .map { |nome, itens| { 'nome' => nome, 'conversas' => itens.map { |item| item.slice(*DA_CONVERSA) } } }
                   .sort_by { |grupo| [-grupo['conversas'].size, grupo['nome'].to_s] }
  end

  # O que o Guia lê para responder com os motivos. O cliente já vem com o link da conversa, pronto para citar.
  # `conversation_id` é o número da tela, como em toda leitura dele.
  def para_o_guia(visiveis)
    motivos = grupos(visiveis)
    { 'revisao' => id, 'titulo' => titulo, 'pedido' => pedido, 'situacao' => status, 'andamento' => resumo, 'selecao' => selecao,
      'motivos' => motivos.map { |grupo| { 'motivo' => grupo['nome'], 'quantas' => grupo['conversas'].size } },
      'conversas' => uma_de_cada(motivos) }
  end

  # Um motivo de cada vez, do mais comum ao menos: quem lê só a primeira parte vê exemplos de todos.
  def uma_de_cada(motivos)
    filas = motivos.map { |grupo| grupo['conversas'].map { |lida| linha_do_guia(grupo['nome'], lida) } }
    maior = filas.map(&:size).max.to_i
    (0...maior).flat_map { |vez| filas.filter_map { |fila| fila[vez] } }
  end

  def linha_do_guia(nome, lida)
    mensagem = "?messageId=#{lida['mensagem']}" if lida['mensagem']
    { 'cliente' => "[#{quem_e(lida)}](/app/accounts/#{account_id}/conversations/#{lida['numero']}#{mensagem})",
      'motivo' => nome, 'por_que' => lida['motivo'], 'trecho' => lida['trecho'], 'quem_disse' => lida['disse'],
      'conversation_id' => lida['numero'] }.compact
  end

  # Colchete e barra invertida no nome quebrariam o link.
  def quem_e(lida)
    lida['cliente'].to_s.tr('[]', '()').delete('\\\\').presence || "Conversa #{lida['numero']}"
  end

  def lidos(visiveis)
    return resultados if visiveis.nil?

    resultados.filter_map do |resultado|
      id = resultado['conversa_id']
      resultado.merge('cliente' => visiveis[id]).compact if visiveis.key?(id)
    end
  end

  # As categorias que a IA já deu nesta revisão, da mais comum, para ela repetir o mesmo nome e a contagem valer.
  def categorias_conhecidas(limite = 20)
    resultados.pluck('categoria').tally.sort_by { |nome, quantas| [-quantas, nome] }.first(limite).map(&:first)
  end
end
