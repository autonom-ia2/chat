# O que a tela das perguntas prontas mostra (#4012). Só lê o que está guardado: quem vai ao Instagram é Perguntas#conferir!.
#
# - `estado`: o da Instagram::Porta. `no_instagram`: as que estão lá, nil quando ninguém conseguiu ler agora há pouco.
# - `daqui`: as que o dono vê e pode mostrar. `origem`: se são as dele ('dono'), as que o agente escreveu ('agente') ou as
#   gerais ('gerais'). `de_antes`: o outro conjunto, para voltar.
# - `sugestao`: as mais curtas, depois de uma recusa. `recusas`: na segunda, a tela leva ao suporte.
# - `entrar`: o login caiu, mesmo no meio de uma publicação; a tela para de esperar e pede para entrar.
# - `falta_escrever`: ninguém escreveu ainda e a IA pode; a tela pede uma vez.
class Instagram::Portas::PerguntasNaTela
  def initialize(perguntas, escritor)
    @perguntas = perguntas
    @escritor = escritor
  end

  def call
    { estado: porta.estado, no_instagram: no_instagram, daqui: daqui, de_antes: @perguntas.de_antes, sugestao: porta.sugestao,
      origem: origem, recusas: porta.tentativas, falta_escrever: falta_escrever?, agente: agente,
      pode_escrever: @escritor.disponivel?, entrar: @perguntas.precisa_entrar? }
  end

  private

  def porta
    @perguntas.porta
  end

  def quem
    @quem ||= Instagram::Portas::QuemResponde.new(@perguntas.inbox)
  end

  # `escreve`: é da plataforma, e escreve com o que sabe; o robô de outro sistema só responde. `da_para_ter`: ninguém
  # responde ainda e a conta pode criar um agente.
  def agente
    { nome: quem.nome, escreve: quem.agente.present?,
      da_para_ter: quem.nome.nil? && Autonomia::Agents::Config.enabled?(@perguntas.inbox.account) }
  end

  # Quando trocaram por fora, a cópia é o que foi visto lá na última conferência.
  def no_instagram
    @perguntas.no_instagram || (Instagram::Portas::Grupos.textos(porta.antes) if porta.estado == 'mudou_fora')
  end

  def daqui
    porta.perguntas.presence || porta.sugestao.presence || gerais
  end

  def origem
    return 'dono' if porta.perguntas.any?

    porta.sugestao.any? && quem.agente ? 'agente' : 'gerais'
  end

  def gerais
    I18n.with_locale(@perguntas.inbox.account.locale) { I18n.t('instagram_portas.perguntas_gerais') }
  end

  def falta_escrever?
    quem.agente.present? && @perguntas.pode_sugerir? && @escritor.disponivel?
  end
end
