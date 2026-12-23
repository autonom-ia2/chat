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
    @turnos = turnos
    @avisos = turnos.where(E_AVISO).reorder(created_at: :desc, id: :desc)
  end

  # `falas`: os ids dos turnos da pessoa que estão no histórico. -> os ids dos turnos de aviso.
  def escolher(falas)
    recentes = @avisos.limit(RECENTES).pluck(:id)
    return recentes if recentes.empty? || falas.empty?

    recentes | @avisos.where(id: anteriores(falas)).pluck(:id)
  end

  private

  # O turno logo antes de cada fala, seja ele qual for: com outra fala no meio, o aviso não é desta.
  def anteriores(falas)
    sequencia = @turnos.reorder(nil).select('id, LAG(id) OVER (ORDER BY created_at, id) AS anterior')
    ::Autonomia::Guide::Turno.from(sequencia, :sequencia).where(sequencia: { id: falas }).pluck('sequencia.anterior').compact
  end
end
