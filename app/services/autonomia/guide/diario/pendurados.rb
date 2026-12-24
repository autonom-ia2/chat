# O que o Rails mexe sem passar pelo model quando um registro é apagado (#4085): `dependent: :nullify` solta os filhos
# por `update_all` e `dependent: :delete_all` (ou `:delete`) apaga por SQL direto. O caderno não veria nenhum dos dois,
# e o desfazer devolvia o registro sem o que estava ligado a ele. Lido ANTES de apagar, com os valores de cada filho.
class Autonomia::Guide::Diario::Pendurados
  # Acima disto o passo ficaria lento; a tabela vira pendência, e a pessoa fica sabendo.
  MAXIMO = 500
  # Filas que falam com o cliente quando chega a hora. Recriadas com a hora já passada, sairiam atrasadas: não voltam, e
  # a execução diz isso.
  FILAS = %w[automation_rule_pending_executions conversation_monitor_automation_deliveries].freeze
  APAGAM = %i[delete_all delete].freeze
  SOLTAM = %i[nullify].freeze

  def initialize(objeto, sessao)
    @objeto = objeto
    @sessao = sessao
  end

  def anotar
    @objeto.class.reflect_on_all_associations.each do |associacao|
      next unless (APAGAM + SOLTAM).include?(associacao.options[:dependent]) && direta?(associacao)

      filhos = @objeto.association(associacao.name).scope.limit(MAXIMO + 1).to_a
      anotar_filhos(associacao, filhos)
    end
  end

  private

  def direta?(associacao)
    %i[has_many has_one].include?(associacao.macro) && !associacao.through_reflection? &&
      ::Autonomia::Guide::Diario.registravel_da?(associacao.klass)
  end

  def anotar_filhos(associacao, filhos)
    return @sessao.nao_volta(associacao.klass.table_name) if filhos.size > MAXIMO

    apaga = APAGAM.include?(associacao.options[:dependent])
    @sessao.sem_filhos(associacao.klass.table_name) if apaga && filhos.empty?
    return if FILAS.include?(associacao.klass.table_name)

    colunas = colunas_do_vinculo(associacao)
    filhos.each { |filho| apaga ? apagado(filho) : solto(filho, colunas) }
  end

  def colunas_do_vinculo(associacao) = [*associacao.foreign_key, associacao.type].compact.map(&:to_s)

  def apagado(filho)
    ::Autonomia::Guide::Diario.anotar(filho, 'destroy', antes: ::Autonomia::Guide::Diario.linha(filho))
  end

  def solto(filho, colunas)
    ::Autonomia::Guide::Diario.anotar(filho, 'update', antes: ::Autonomia::Guide::Diario.linha(filho, colunas),
                                                       depois: colunas.index_with(nil))
  end
end
