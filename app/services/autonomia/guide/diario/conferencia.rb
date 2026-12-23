# O que fica no caderno no fim do passo: só o que de fato está no banco, e uma mudança por linha (#855, #4085).
#
# Uma transação que voltou atrás dentro do endpoint deixou anotação de algo que não aconteceu; aqui ela sai. E a mesma
# linha alterada várias vezes no passo vira uma mudança só: o valor antes da primeira e o que ficou depois da última,
# lido do banco. Sem isto, a plataforma que ajusta a linha por fora do model logo depois (`update_columns`, `touch`)
# fazia a anotação inteira ser descartada, e o desfazer não devolvia nada.
class Autonomia::Guide::Diario::Conferencia
  def initialize(entradas)
    @entradas = entradas
  end

  def mudancas
    proprias = sem_o_que_nasceu_no_passo
    alteracoes = proprias.select { |entrada| entrada.operacao == 'update' }.group_by { |entrada| chave(entrada) }
    juntas = proprias.filter_map do |entrada|
      next entrada unless entrada.operacao == 'update'

      juntar(alteracoes[chave(entrada)]) if alteracoes[chave(entrada)].last.equal?(entrada)
    end
    juntas.select { |entrada| ficou?(entrada) }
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

  def juntar(alteracoes)
    antes = alteracoes.reverse.map(&:antes).reduce({}, :merge)
    depois = alteracoes.map(&:depois).reduce({}, :merge)
    atual = atual_de(alteracoes.last)
    alteracoes.last.dup.tap do |junta|
      junta.antes = antes
      junta.depois = atual.present? ? atual.slice(*depois.keys) : depois
    end
  end

  def ficou?(entrada)
    case entrada.operacao
    when 'create' then atual_de(entrada).present?
    when 'destroy' then atual_de(entrada).blank?
    else entrada.antes != entrada.depois
    end
  end

  def atual_de(entrada) = ::Autonomia::Guide::Diario.linha(entrada.objeto)
end
