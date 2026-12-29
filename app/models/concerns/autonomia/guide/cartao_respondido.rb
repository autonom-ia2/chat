# O cartão de um turno que já teve resposta na conversa (`CartoesAbertos`): não pergunta mais, e o toque nele não faz nada.
module Autonomia::Guide::CartaoRespondido
  # Até 25/12/2026, o cartão que dava lugar a outro ficava marcado assim: no diagnóstico, ou no `acao` do que chegou parado.
  CORRIGIDA_ANTES = 'corrigida_em'.freeze
  TROCADA_ANTES = 'trocada'.freeze
  PARADA_ANTES = 'ja_foi'.freeze

  def respondida?
    return false if acao.blank?

    acao.values_at(::Autonomia::Guide::CartoesAbertos::RESPONDIDA, PARADA_ANTES).any? || trocada? || diagnostico.to_h[CORRIGIDA_ANTES].present?
  end

  # Deu lugar a outro antes de a pessoa o ver: não aparece.
  def trocada? = acao_estado == self.class::ACAO_CANCELADA && diagnostico.to_h[TROCADA_ANTES].present?

  # Sem toque da pessoa, ou sem desfecho conhecido.
  def acao_aberta? = acao_estado == self.class::ACAO_COMECOU || (acao_estado.nil? && !respondida?)

  # O que o "Sim" fez, com o Desfazer; nil no cartão que não foi feito.
  def feito_pelo_sim = (::Autonomia::Guide::PassoDoSim.para_tela(self) if acao_estado == self.class::ACAO_FEITA)

  def acao_para_tela(proximas)
    na_tela = respondida? ? acao.merge(::Autonomia::Guide::CartoesAbertos::RESPONDIDA => true) : acao
    proximas.empty? ? na_tela : na_tela.merge('fila' => na_tela['fila'].to_h.merge('proximas' => proximas))
  end
end
