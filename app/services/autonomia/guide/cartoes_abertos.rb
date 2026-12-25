# Os cartões que o Guia propôs a esta pessoa, em qualquer conversa dela, e que ainda perguntam (#4085). O cartão é só para a
# ideia do Guia: quando a pessoa responde escrevendo ou falando, ele faz na hora, e o cartão que pedia a mesma coisa para de
# perguntar. Sem isto, um toque nele faria outra vez.
class Autonomia::Guide::CartoesAbertos
  # No `acao` do cartão: ele já teve resposta na conversa, e nem o toque de uma aba atrasada vale mais.
  RESPONDIDA = 'respondida'.freeze
  NOMES = %w[title name nome].freeze
  # Os estados em que o "Sim" do cartão ainda faz.
  PARADOS = [nil, ::Autonomia::Guide::Turno::ACAO_CANCELADA].freeze
  # A pessoa tocou no "Sim" enquanto o Guia lia o que ela escreveu: um pedido só, feito uma vez.
  JA_TOCADO = 'Não executei: a pessoa acabou de tocar no "Sim" deste cartão, e o toque já faz isto: "%<frase>s". Se é a mesma coisa, diga ' \
              'em uma frase curta que já está sendo cuidado e siga para o que falta. Só se ela pediu outra, além dessa, chame de novo.'.freeze

  # `turno`: o da pergunta de agora; nil fora de uma conversa. `lembrados`: os cartões de que o modelo já foi avisado nesta pergunta.
  def initialize(turno, acao:, dados:, lembrados: [])
    dados = dados.to_h.with_indifferent_access
    @turno = turno
    @acao = acao.to_s
    @caminho = em_texto(dados[:caminho])
    @corpo = campos(dados[:corpo])
    @lembrados = lembrados
  end

  # Fecha antes de fazer, por causa do toque que chegar no meio. O que não foi feito volta a perguntar.
  # -> [o resultado do bloco, os pedidos dos cartões que pararam]
  def respondidos
    fechados = fechar { |turno| !outra_mensagem?(turno) }
    lembrar!(tocado_agora)

    resultado = yield
    # Sem saber se foi feito, o toque também não pode repetir.
    feito = resultado.ok || resultado.incerto
    [resultado, feito ? fechados.keys.map(&:pedido_id) : []]
  rescue ::Autonomia::Guide::AndamentoAnterior::NaoRepetir
    feito = true
    raise
  ensure
    reabrir(fechados) unless feito
  end

  # -> os pedidos dos cartões que pararam de perguntar.
  def fechar_pedidos = fechar.keys.map(&:pedido_id)

  private

  # O que a pessoa recusou também: o "Sim" continua no cartão, para ela mudar de ideia. -> { turno => o estado em que estava }
  def fechar
    parados = iguais.where(acao_estado: PARADOS).select { |turno| mesma_coisa?(turno) && (!block_given? || yield(turno)) }
    parados.each_with_object({}) do |turno, fechados|
      turno.with_lock do
        # O toque no "Sim" chegou primeiro: quem responde é ele.
        next if PARADOS.exclude?(turno.acao_estado) || turno.respondida?

        antes = turno.acao_estado
        turno.update!(acao_estado: ::Autonomia::Guide::Turno::ACAO_CANCELADA, acao: turno.acao.merge(RESPONDIDA => true))
        fechados[turno] = antes
      end
    end
  end

  def reabrir(fechados)
    fechados.to_h.each { |turno, antes| turno.update!(acao_estado: antes, acao: turno.acao.except(RESPONDIDA)) }
  end

  def lembrar!(turno)
    return if turno.nil?

    @lembrados << turno.id
    raise ::Autonomia::Guide::AndamentoAnterior::NaoRepetir, format(JA_TOCADO, frase: turno.acao.dig('descricao', 'frase'))
  end

  # Só o que começou depois desta pergunta: o que ela já via feito quando escreveu é outro pedido.
  def tocado_agora
    return if @turno.nil? || !@acao.start_with?('POST ')

    tocados = iguais.where(acao_estado: [::Autonomia::Guide::Turno::ACAO_COMECOU, ::Autonomia::Guide::Turno::ACAO_FEITA])
    tocados.where(updated_at: @turno.created_at..).where.not(id: @lembrados).find do |turno|
      comecou = turno.diagnostico.to_h[::Autonomia::Guide::ConferenciaDaAcao::COMECOU_EM]
      comecou.present? && Time.zone.parse(comecou) > @turno.created_at && mesma_coisa?(turno) && !outra_mensagem?(turno)
    end
  end

  def iguais
    return ::Autonomia::Guide::Turno.none if @turno.nil?

    ::Autonomia::Guide::Turno.where(account_id: @turno.account_id, user_id: @turno.user_id).where.not(id: @turno.id)
                             .where("autonomia_guide_turns.acao ->> 'nome' = ?", @acao)
  end

  # A mesma ação no mesmo registro, mexendo no mesmo campo: a hora trocada é o mesmo pedido, e o telefone não é o nome. No que
  # ainda não existe, o registro é o nome e o cliente: duas etiquetas são duas. Em outra conversa, a ideia de antes para o mesmo
  # registro pode ser outro assunto (duas mensagens ao mesmo cliente): só a igual, ou a nova de mesmo nome.
  def mesma_coisa?(turno)
    outro = campos(turno.acao.dig('dados', 'corpo'))
    return false unless em_texto(turno.acao.dig('dados', 'caminho')) == @caminho
    return true if outro == @corpo

    return outro.keys.intersect?(@corpo.keys) && turno.conversation_id == @turno.conversation_id if @caminho.any?

    quem(outro) == quem(@corpo) && (turno.conversation_id == @turno.conversation_id ? outro.keys.intersect?(@corpo.keys) : nome(@corpo).any?)
  end

  # Duas mensagens ao mesmo cliente são duas: a que ela pediu sai, e a outra ideia continua esperando.
  def outra_mensagem?(turno)
    @acao == ::Autonomia::Guide::ConferenciaDaAcao::MENSAGEM && campos(turno.acao.dig('dados', 'corpo'))[:content] != @corpo[:content]
  end

  def nome(corpo) = corpo.values_at(*NOMES).map { |nome| nome.to_s.strip }.compact_blank

  def quem(corpo) = [nome(corpo), ::Autonomia::Guide::AlvoDoPasso.no_corpo(corpo).transform_values(&:to_s)]

  # { campaign: { title: … } } e { title: … } são o mesmo pedido.
  def campos(corpo)
    corpo = corpo.to_h.with_indifferent_access
    dentro = corpo.values.first
    corpo.size == 1 && dentro.is_a?(Hash) ? dentro : corpo
  end

  def em_texto(caminho) = caminho.to_h.to_h { |nome, valor| [nome.to_s, valor.to_s] }
end
