# O que o Guia diz quando fez as mudanças e o modelo não devolveu o texto (#4082).
#
# Sem isto a pessoa via as mudanças na lista e um aviso de que não deu para escrever a resposta, sem saber se podia pedir de
# novo; e pedir de novo podia fazer tudo outra vez. O que foi feito está anotado em cada passo, com a frase que o próprio
# Guia escreveu: a resposta sai daí, sem outra ida ao modelo.
class Autonomia::Guide::RespostaDoFeito
  # O resto está na lista do que ele fez, logo abaixo da resposta.
  MAX_LINHAS = 6
  MAX_FRASE = 200

  # `execucao`: o resumo da `Execucao` do turno. `acao`: a proposta que espera o toque da pessoa, ou nil.
  def initialize(execucao, acao: nil)
    @passos = Array(execucao.to_h['passos'])
    @acao = acao
  end

  # -> o texto, ou nil quando nada foi feito.
  def texto
    return if feitos.empty?

    [lista, (frase(:em_parte) if recusados.any?), (o_que_falta if @acao), frase(:continuar)].compact.join("\n\n")
  end

  private

  def feitos
    @feitos ||= @passos.select { |passo| passo['ok'] }.map { |passo| passo['frase'].to_s.squish.truncate(MAX_FRASE) }.compact_blank
  end

  # A campanha a que falta algo não tem o que confirmar ainda (#4085): o cartão leva a completar.
  def o_que_falta = @acao.dig(:descricao, :conserto, :falta) || frase(:confirmar)

  def recusados = @passos.reject { |passo| passo['ok'] }

  def lista
    linhas = feitos.first(MAX_LINHAS)
    sobra = feitos.size - linhas.size
    linhas += [frase(:mais, count: sobra)] if sobra.positive?
    [frase(:feito), '', *linhas.map { |linha| "- #{linha}" }].join("\n")
  end

  def frase(chave, **) = I18n.t("autonomia.guide.resposta_do_feito.#{chave}", **)
end
