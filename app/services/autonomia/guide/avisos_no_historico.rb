# Os avisos do Guia que entram no histórico da conversa (#4082), além do que a pessoa escreveu e do que ele respondeu:
#
# - os mais recentes, que ela vê no fim do painel;
# - aquele a que ela respondeu, o que estava logo acima do que ela escreveu. Sem ele, "o que é isso?" ficaria na conversa
#   sem o aviso de que fala.
#
# Os outros o Guia lê em `autonomia/avisos`.
class Autonomia::Guide::AvisosNoHistorico
  RECENTES = 3
  # O turno em que o Guia falou primeiro (`Turno.do_aviso`).
  E_AVISO = "diagnostico ->> 'aviso_id' IS NOT NULL".freeze

  # `turnos`: os da conversa.
  def initialize(turnos)
    @avisos = turnos.where(E_AVISO).reorder(created_at: :desc, id: :desc)
  end

  # `falas`: os turnos da pessoa que estão no histórico, na ordem em que aconteceram. -> os ids dos turnos de aviso.
  def escolher(falas)
    recentes = @avisos.limit(RECENTES).pluck(:id)
    return recentes if recentes.empty? || falas.empty?

    recentes | respondidos(falas)
  end

  private

  def respondidos(falas)
    linha = marcas(falas.first.created_at).map { |marca| [*marca, :aviso] } +
            falas.map { |turno| [turno.created_at, turno.id, :pessoa] }
    linha.sort.each_cons(2).filter_map { |antes, depois| antes[1] if antes.last == :aviso && depois.last == :pessoa }
  end

  # Os avisos desde a primeira fala, e o que veio logo antes dela: é comum a conversa começar por um aviso.
  def marcas(inicio)
    @avisos.where(created_at: ...inicio).limit(1).pluck(:created_at, :id) + @avisos.where(created_at: inicio..).pluck(:created_at, :id)
  end
end
