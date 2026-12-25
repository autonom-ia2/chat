# Os desfechos do turno do Guia em que o modelo não escreveu a resposta (#4082).
module Autonomia::Guide::Chat::Desfechos
  private

  def desfecho(**) = ::Autonomia::Guide::Chat::Result.new(**)

  def unavailable(execucao = nil)
    desfecho(text: nil, navigation: nil, grounded: false, confidence: nil,
             available: false, escalate: false, execucao: execucao, tarefa: @contexto&.tarefa, graficos: nil,
             revisao: @contexto&.revisao, na_conversa: @contexto&.na_conversa,
             cartoes_respondidos: @contexto&.cartoes_respondidos.presence)
  end

  # Por que o texto não veio, para quem for investigar: só um código ou a classe do erro.
  def veio_sem_texto(motivo)
    @registro&.falha = motivo
    Rails.logger.warn("[autonomia][guide][chat] sem texto account=#{@account&.id} motivo=#{motivo}")
  end

  # O Guia mexeu na conta e o texto não veio (#4082): a resposta conta o que foi feito, e a pessoa segue daí em vez de
  # pedir tudo outra vez. Nil quando nada foi feito.
  def pelo_feito(execucao, acao:, navs:)
    texto = ::Autonomia::Guide::RespostaDoFeito.new(execucao, acao: acao).texto
    return if texto.nil?

    desfecho(text: texto, navigation: navs.first, navigations: navs, grounded: false, confidence: nil, available: true,
             escalate: false, execucao: execucao, acao: acao, artigo: contexto.artigos.first, artigos: contexto.artigos,
             lembrancas: contexto.lembrancas, tarefa: contexto.tarefa, graficos: contexto.graficos.presence,
             revisao: contexto.revisao, na_conversa: contexto.na_conversa, do_servidor: true,
             cartoes_respondidos: contexto.cartoes_respondidos.presence)
  end

  # O Guia está no ar, mas o modelo não devolveu resposta (o portão não retém mais
  # resposta do Guia, #914). A tela pede para perguntar de novo — sem oferecer
  # suporte e sem dizer que o produto caiu.
  # A ação proposta e as telas escolhidas vêm junto: o cartão da ação traz a própria frase do que vai acontecer,
  # e o botão de tela leva aonde o Guia escolheu. Sem eles a pessoa perguntava de novo, e o Guia relia tudo.
  # Os gráficos também (#3158): os números vieram da ferramenta, não do modelo.
  def retido(execucao = nil, acao: nil, navs: [])
    desfecho(text: nil, navigation: navs.first, navigations: navs, grounded: false, confidence: nil,
             available: true, escalate: false, retido: true, execucao: execucao, acao: acao,
             tarefa: contexto.tarefa, graficos: contexto.graficos.presence, revisao: contexto.revisao,
             na_conversa: contexto.na_conversa, cartoes_respondidos: contexto.cartoes_respondidos.presence)
  end

  def preparing
    @registro&.sem_resposta('preparando')
    desfecho(
      text: I18n.t('autonomia.guide.preparando'),
      navigation: nil, grounded: false, confidence: nil, available: true, escalate: false, graficos: nil
    )
  end
end
