# As ações sem desfazer que o Guia propôs neste turno, na ordem. A tela mostra uma de cada vez (`FilaDeAcoes`).
#
# O modelo também propõe de novo para corrigir: a mesma mudança, no mesmo registro, pedida numa ida seguinte toma o lugar
# da anterior. Criar e mandar (POST) sempre somam: duas campanhas ou duas mensagens podem vir uma em cada ida. A que veio
# igual em tudo é a mesma, e fica uma só. E a campanha a que faltava algo, proposta de novo com o mesmo nome ou no
# mesmo registro, é a mesma completada.
#
# Só uma a que falta algo entra por vez: tocar no conserto dela volta para a conversa, e a seguinte ficaria escondida. A
# outra o Guia diz que vem depois, e segue com ela na conversa.
class Autonomia::Guide::Propostas
  def initialize
    @propostas = []
  end

  # `ida`: em qual ida ao modelo ela veio.
  # -> { total:, no_lugar_de: a frase da que saiu, ou nil }, ou { depois_de: a frase da que falta completar }. Com
  # `falta_em_outra: true` quando outra, proposta antes, ainda pede algo.
  def propor(nova, ida)
    lugar = lugar_da(nova, ida)
    incompleta = a_completar_antes_de(nova) unless lugar
    return { depois_de: incompleta.dig(:descricao, :frase) } if incompleta

    saiu = @propostas[lugar][:proposta] if lugar
    @propostas[lugar || @propostas.size] = { proposta: nova, ida: ida }
    { total: @propostas.size, no_lugar_de: frase_da_que_saiu(saiu, nova), **falta_em_outra(nova) }
  end

  # O `acao` da resposta: a primeira, com as próximas na fila; nil sem nenhuma.
  def montar = ::Autonomia::Guide::FilaDeAcoes.montar(@propostas.pluck(:proposta))

  private

  # A repetida igual em tudo não tirou nada.
  def frase_da_que_saiu(saiu, nova) = (saiu.dig(:descricao, :frase) if saiu && corpo_de(saiu) != corpo_de(nova))

  def falta_em_outra(nova)
    @propostas.pluck(:proposta).without(nova).any? { |proposta| falta_algo?(proposta) } ? { falta_em_outra: true } : {}
  end

  def a_completar_antes_de(nova)
    @propostas.pluck(:proposta).find { |proposta| falta_algo?(proposta) } if falta_algo?(nova)
  end

  # O lugar da proposta que esta repete ou corrige; nil quando ela é outra mudança.
  def lugar_da(nova, ida)
    do_alvo = @propostas.each_index.select { |lugar| alvo_de(@propostas[lugar][:proposta]) == alvo_de(nova) }
    igual = do_alvo.find { |lugar| corpo_de(@propostas[lugar][:proposta]) == corpo_de(nova) }
    return igual if igual

    do_alvo.find { |lugar| @propostas[lugar][:ida] != ida && corrige?(@propostas[lugar][:proposta], nova) }
  end

  def corrige?(anterior, nova)
    return true unless nova[:nome].start_with?('POST ')

    falta_algo?(anterior) && (nova[:nome].include?(':') || (titulo_de(nova).present? && titulo_de(nova) == titulo_de(anterior)))
  end

  # A campanha sem público ou com a mensagem pela metade (`CartaoDaCampanha`).
  def falta_algo?(proposta) = proposta.dig(:descricao, :conserto).present?

  # A plataforma aceita os campos da campanha soltos ou dentro de `campaign`.
  def titulo_de(proposta)
    corpo = corpo_de(proposta).to_h.with_indifferent_access
    (corpo[:campaign].is_a?(Hash) ? corpo[:campaign] : corpo)[:title]
  end

  # A ação e o registro.
  def alvo_de(proposta) = [proposta[:nome], proposta.dig(:dados, :caminho).to_h.transform_values(&:to_s)]

  def corpo_de(proposta) = proposta.dig(:dados, :corpo)
end
