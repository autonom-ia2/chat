# Os cartões que o Guia propôs nesta conversa e que ainda perguntam (#4085). O cartão é só para a ideia do Guia: quando a pessoa
# responde escrevendo ou falando, ele faz na hora, e o cartão que pedia a mesma coisa para de perguntar. Sem isto, um toque
# nele faria outra vez.
#
# A mesma coisa é a mesma ação no mesmo registro. Com um igual em tudo entre eles, só ele.
class Autonomia::Guide::CartoesAbertos
  # No `acao` do cartão: ele já teve resposta na conversa, e nem o toque de uma aba atrasada vale mais.
  RESPONDIDA = 'respondida'.freeze

  def initialize(conversa, acao:, dados:)
    dados = dados.to_h.with_indifferent_access
    @conversa = conversa
    @acao = acao.to_s
    @caminho = em_texto(dados[:caminho])
    @corpo = dados[:corpo].to_h
  end

  # Fecha antes de fazer, por causa do toque que chegar no meio. O que não foi feito volta a perguntar.
  # -> [o resultado do bloco, os pedidos dos cartões que pararam]
  def respondidos
    fechados = fechar
    resultado = yield
    # Sem saber se foi feito, o toque também não pode repetir.
    feito = resultado.ok || resultado.incerto
    [resultado, feito ? fechados.map(&:pedido_id) : []]
  rescue ::Autonomia::Guide::AndamentoAnterior::NaoRepetir
    feito = true
    raise
  ensure
    reabrir(fechados) unless feito
  end

  # -> os pedidos dos cartões que pararam de perguntar.
  def fechar_pedidos = fechar.map(&:pedido_id)

  private

  def fechar
    abertos.select do |turno|
      turno.with_lock do
        # O toque no "Sim" chegou primeiro: quem responde é ele.
        next false unless turno.acao_estado.nil?

        turno.update!(acao_estado: ::Autonomia::Guide::Turno::ACAO_CANCELADA, acao: turno.acao.merge(RESPONDIDA => true))
      end
    end
  end

  def reabrir(fechados)
    Array(fechados).each { |turno| turno.update!(acao_estado: nil, acao: turno.acao.except(RESPONDIDA)) }
  end

  def abertos
    return [] if @conversa.nil?

    da_acao = @conversa.turnos.where(acao_estado: nil).where("autonomia_guide_turns.acao ->> 'nome' = ?", @acao)
                       .select { |turno| em_texto(turno.acao.dig('dados', 'caminho')) == @caminho }
    da_acao.select { |turno| turno.acao.dig('dados', 'corpo').to_h == @corpo }.presence || da_acao
  end

  def em_texto(caminho) = caminho.to_h.to_h { |nome, valor| [nome.to_s, valor.to_s] }
end
