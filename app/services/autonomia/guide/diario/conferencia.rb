# O que fica no caderno no fim do passo: só o que de fato está no banco (#855, #4085).
#
# Uma transação que voltou atrás dentro do endpoint deixou anotação de algo que não aconteceu; aqui ela sai. As alterações
# da mesma linha ficam separadas e na ordem em que aconteceram: é assim que o desfazer devolve dois registros que trocaram
# de nome entre si. O que alguém mudou por cima depois continua anotado como o Guia gravou, e vira conflito ao desfazer.
class Autonomia::Guide::Diario::Conferencia
  def initialize(entradas)
    @entradas = entradas
  end

  def mudancas
    proprias = sem_o_que_nasceu_no_passo
    alteracoes, resto = proprias.partition { |entrada| entrada.operacao == 'update' }
    ficaram = alteracoes.group_by { |entrada| chave(entrada) }.values.flat_map { |da_linha| as_que_ficaram(da_linha) }
    ficaram += resto.select { |entrada| ficou?(entrada) }
    ficaram = ficaram.to_set.compare_by_identity
    proprias.select { |entrada| ficaram.include?(entrada) }
  end

  private

  def chave(entrada) = [entrada.tabela, entrada.record_id]

  # Linha que NASCEU neste passo não tem "antes" a restaurar: o que existia antes do Guia era nada. Alterá-la ou
  # apagá-la no mesmo passo não vira mudança — só a criação conta, e só se a linha ainda existe. Sem isto, criar e
  # apagar na mesma requisição deixava só o "apagou", e o desfazer recriava uma linha que nunca existiu (teste de
  # produção, 03/10/2026).
  def sem_o_que_nasceu_no_passo
    nascidas = @entradas.select { |entrada| entrada.operacao == 'create' }.to_set { |entrada| chave(entrada) }
    @entradas.reject { |entrada| entrada.operacao != 'create' && nascidas.include?(chave(entrada)) }
  end

  # A linha está como antes da primeira alteração: nada ficou. Está como antes da última: só a última voltou atrás
  # (savepoint). A linha que sumiu foi apagada depois, no mesmo passo: as alterações valem, e voltam depois dela.
  def as_que_ficaram(alteracoes)
    atual = atual_de(alteracoes.last)
    return alteracoes if atual.blank?
    return [] if voltou?(atual, alteracoes.reverse.map(&:antes).reduce({}, :merge))

    alteracoes = alteracoes[0..-2] while voltou?(atual, alteracoes.last.antes)
    alteracoes
  end

  def voltou?(atual, antes) = atual.slice(*antes.keys) == antes

  def ficou?(entrada) = entrada.operacao == 'create' ? atual_de(entrada).present? : atual_de(entrada).blank?

  def atual_de(entrada) = ::Autonomia::Guide::Diario.linha(entrada.objeto)
end
