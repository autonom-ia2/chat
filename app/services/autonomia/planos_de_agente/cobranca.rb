# #3719 PR 2 (decisões 5, 6, 11 e 13): o aceite da cobrança de um agente contratado ("OK, quero continuar") e a parada
# dela ("Parar a cobrança"), com a janela que a tela mostra antes de cada um.
#
#   cobranca = Autonomia::PlanosDeAgente::Cobranca.new(agent:, user:)
#   cobranca = Autonomia::PlanosDeAgente::Cobranca.new(agent:, quem: 'Super admin: Nome · e-mail') # o super admin (PR 5b)
#   cobranca = Autonomia::PlanosDeAgente::Cobranca.da_prospeccao(account, user:)                   # sem agente (#3912)
#   cobranca.estado                     # => o plano para a tela, quem resolve e as janelas que valem agora
#   cobranca.aceitar(versao: '...')     # => o estado depois | levanta Invalida(codigo)
#   cobranca.parar(versao: '...')       # => idem
#   cobranca.historico                  # => as linhas do registro, da mais nova para a mais antiga
#
# Regras:
# - mês cheio a partir do dia em que começa a cobrar (19/12 → 18/01), sem proporcional (decisão 13);
# - aceitar nos dias grátis não come os dias: cobra a partir do dia seguinte ao último dia grátis. Na pausa, cobra a
#   partir de hoje e o agente volta na hora. Voltando atrás de uma parada que ainda não chegou ao fim: cobra a partir do
#   dia seguinte ao último dia que ele já atende;
# - parar nos dias grátis: atende até o último dia grátis e nada é cobrado. Pagando: atende até o fim do mês pago;
# - `versao` é a da janela que a tela mostrou: outra (o preço ou uma data mudou com a janela aberta) recusa com
#   `aviso_mudou`, e a tela mostra a janela nova;
# - tocar de novo no que já vale (aceitar com o aceite vigente, parar com a parada vigente) não grava outra linha e
#   devolve o estado (o segundo toque, ou outra aba). Fora disso, o pedido que não cabe na situação recusa: `liberado`
#   (a conta não paga) ou `nada_a_parar` (sem aceite vigente, ou já em pausa).
# Uma trava na conta (linha de `accounts`) evita que dois toques ao mesmo tempo gravem fora de ordem. Quem pode
# aceitar e parar é só o administrador da conta (decisão 6): o controller confere. O super admin também para (decisão
# 11, PR 5b): ele não é usuário da conta, então chega sem `user` e com `quem`, o nome que vai na linha do registro.
# A Prospecção (#3912) não tem agente: a cobrança é da conta, com o nome e os textos dela (`TextoDaJanela`, `proprio`).
class Autonomia::PlanosDeAgente::Cobranca
  Gratis = Autonomia::Agents::Contratados::Gratis
  VERSAO = 'v1'.freeze
  # O texto da janela (itens com ícone, datas e preço): `TextoDaJanela` (#3896).
  Texto = Autonomia::PlanosDeAgente::TextoDaJanela
  delegate :data, to: :Texto, private: true
  # Aceitar e parar a cobrança é dinheiro da conta: só o administrador, tocando na janela que leu na tela. O Guia não
  # faz por ninguém (`Guide::SoNaTelaDosModulos`), como o consentimento de cobranças da Meta.
  SO_NA_TELA_DO_GUIA = ['POST autonomia/agents/:agent_id/plano/aceitar', 'POST autonomia/agents/:agent_id/plano/parar']
                       .index_with('plano_do_contratado')
                       .merge(['POST autonomia/insurance/plano/aceitar', 'POST autonomia/insurance/plano/parar',
                               'POST autonomia/insurance/oferta/comecar'].index_with('plano_da_cotacao'))
                       .merge(['POST autonomia/prospecting/oferta/comecar', 'POST autonomia/prospecting/plano/aceitar',
                               'POST autonomia/prospecting/plano/parar'].index_with('plano_da_prospeccao')).freeze
  # Ler o plano e o histórico também fica fora do Guia: dinheiro da conta não entra no catálogo dele (`Guide::Acoes`).
  # A faixa da página do agente já mostra a situação a quem abre a tela.
  FORA_DO_GUIA = ['GET autonomia/agents/:agent_id/plano', 'GET autonomia/agents/:agent_id/plano/historico',
                  'GET autonomia/insurance/plano', 'GET autonomia/insurance/plano/historico', 'GET autonomia/insurance/oferta',
                  'GET autonomia/prospecting/oferta', 'GET autonomia/prospecting/plano',
                  'GET autonomia/prospecting/plano/historico'].freeze

  class Invalida < StandardError
    attr_reader :codigo

    def initialize(codigo)
      @codigo = codigo
      super
    end
  end

  # -> os nomes de quem administra a conta (sem a conta de integração): quem a tela manda procurar para aceitar ou parar.
  def self.quem_resolve(account)
    account.administrators.where(account_users: { integration: false }).order(:name).pluck(:name)
  end

  def self.da_prospeccao(account, user: nil, quem: nil)
    new(account: account, chave: Gratis::PROSPECCAO, user: user, quem: quem)
  end

  # Com `agent`, a chave é a do agente. Sem agente, só a Prospecção (`da_prospeccao`).
  def initialize(agent: nil, account: nil, chave: nil, user: nil, quem: nil)
    @account, @chave, @nome = agent ? do_agente(agent) : sem_agente(account, chave)
    @user = user
    @quem = quem || user&.name
  end

  def estado(administrador: false)
    atual = Gratis.estado(@account, @chave)
    Gratis.para_tela(@account, @chave).merge(
      'pode_mudar' => administrador, 'quem_resolve' => quem_resolve,
      'janelas' => administrador ? janelas(atual) : {}
    )
  end

  def aceitar(versao:)
    @account.with_lock do
      atual = Gratis.estado(@account, @chave)
      next if atual.aceite && atual.situacao != Gratis::LIBERADO

      janela = janela_de_aceitar(atual) || raise(Invalida, atual.situacao == Gratis::LIBERADO ? 'liberado' : 'aviso_mudou')
      raise Invalida, 'aviso_mudou' unless versao.to_s == janela['versao']

      gravar(Autonomia::AceiteDeAgente::ACEITOU, janela, de_onde_do_aceite(atual), cobra_desde: cobra_desde(atual))
    end
    estado(administrador: true)
  end

  def parar(versao:)
    @account.with_lock do
      atual = Gratis.estado(@account, @chave)
      next if atual.parada && !atual.pausado?

      janela = janela_de_parar(atual) || raise(Invalida, atual.situacao == Gratis::LIBERADO ? 'liberado' : 'nada_a_parar')
      raise Invalida, 'aviso_mudou' unless versao.to_s == janela['versao']

      gravar(Autonomia::AceiteDeAgente::PAROU, janela, atual.situacao == Gratis::GRATIS ? 'dias_gratis' : 'pagando', atende_ate: atende_ate(atual))
    end
    estado(administrador: true)
  end

  def historico
    Autonomia::AceiteDeAgente.where(account_id: @account.id, agente: @chave).order(created_at: :desc, id: :desc).map do |linha|
      { 'acao' => linha.acao, 'de_onde' => linha.de_onde, 'por' => linha.quem, 'em' => linha.created_at.iso8601,
        'preco_mensal_centavos' => linha.preco_mensal_centavos, 'moeda' => linha.moeda,
        'cobra_desde' => linha.cobra_desde&.iso8601, 'atende_ate' => linha.atende_ate&.iso8601 }
    end
  end

  private

  # As janelas que valem agora, sem a linha do registro na hora do toque (só o servidor a usa, ao gravar).
  def janelas(atual)
    lista = { 'aceitar' => janela_de_aceitar(atual), 'parar' => janela_de_parar(atual) }.compact
    lista.transform_values { |janela| janela.except('registro_do_toque') }
  end

  # Aceitar vale quando a cobrança ainda não está confirmada: nos dias grátis sem aceite, na pausa, ou com uma parada
  # que ainda não chegou ao fim (voltar atrás).
  def pode_aceitar?(atual)
    return false if atual.situacao == Gratis::LIBERADO || atual.ultimo_dia_gratis.nil?

    atual.aceite.nil?
  end

  # Parar vale com o aceite vigente: nos dias grátis ou pagando.
  def pode_parar?(atual)
    atual.aceite.present? && [Gratis::GRATIS, Gratis::PAGANDO].include?(atual.situacao)
  end

  def de_onde_do_aceite(atual)
    return 'pausa' if atual.pausado?

    atual.parada ? 'desfazer' : 'dias_gratis'
  end

  # O primeiro dia cobrado. Nos dias grátis: o dia seguinte ao último. Com uma parada que ainda atende (pagando): o dia
  # seguinte ao último dia já pago. Na pausa: hoje.
  def cobra_desde(atual)
    return atual.ultimo_dia_gratis + 1 if atual.situacao == Gratis::GRATIS
    return atual.parada.atende_ate + 1 if atual.parada && !atual.pausado?

    atual.hoje
  end

  # Até quando atende depois de parar. Nos dias grátis: o último dia grátis. Pagando: o fim do mês pago, contado em
  # meses cheios a partir do primeiro dia cobrado pelo aceite vigente (que pode ainda não ter chegado, quando ele
  # voltou atrás de uma parada: aí o mês pago é o que já corria). Na Cotação, o primeiro dia cobrado de fato (#3807):
  # esperando o agente voltar a cotar, nada novo foi cobrado e ele atende até hoje; o mês já pago de um aceite que
  # desfez a parada (o começo gravado é o próximo ciclo) continua até o fim.
  def atende_ate(atual)
    return atual.ultimo_dia_gratis if atual.situacao == Gratis::GRATIS

    ancora = Gratis.cobra_desde_do(@account, @chave, atual.aceite)
    return [atual.hoje, atual.aceite.cobra_desde - 1].max if ancora.nil?
    return ancora - 1 if ancora > atual.hoje

    fim_do_ciclo(ancora, atual.hoje)
  end

  # O último dia do mês de cobrança, contado a partir de `ancora`, que contém `hoje`.
  def fim_do_ciclo(ancora, hoje)
    meses = ((hoje.year * 12) + hoje.month) - ((ancora.year * 12) + ancora.month)
    meses -= 1 while (ancora >> meses) > hoje
    (ancora >> (meses + 1)) - 1
  end

  def gravar(acao, janela, de_onde, cobra_desde: nil, atende_ate: nil)
    plano = plano!
    Autonomia::AceiteDeAgente.create!(
      account: @account, user: @user, user_name: @quem, plano: plano, agente: @chave, acao: acao, de_onde: de_onde,
      preco_mensal_centavos: plano.preco_mensal_centavos, moeda: plano.moeda, cobra_desde: cobra_desde, atende_ate: atende_ate,
      versao_aviso: janela['versao'], texto_aviso: texto_gravado(janela)
    )
  end

  # A conta que contratou antes do plano existir (sem a tarefa das contas atuais) ganha o plano agora, com o preço e o
  # começo que a tela já mostrava: o aceite aponta para ele. O plano que já existe sem começo grava o começo que a tela
  # mostra (`Gratis.comeco_de`): na Cotação, o agente criado depois do plano, não um de antes já apagado (#3719 PR 3c).
  def plano!
    existente = Autonomia::PlanoDeAgente.de(@account, @chave)
    inicio = existente ? Gratis.comeco_de(@account, @chave, existente) : Gratis.inicio(@account, @chave)
    Autonomia::PlanosDeAgente.comecar!(account: @account, agente: @chave, origem: 'legado', gratis_desde: inicio,
                                       preco: existente || Gratis.preco_sem_plano(@chave, inicio))
  end

  # O preço que a janela mostra: o do plano, ou o que ele vai gravar.
  def preco
    Autonomia::PlanoDeAgente.de(@account, @chave) || Gratis.preco_sem_plano(@chave, Gratis.inicio(@account, @chave))
  end

  def janela_de_aceitar(atual)
    return unless pode_aceitar?(atual)

    quando = chave_do_quando(atual)
    espera = { 'sem_conexao_gratis' => '_espera_gratis' }.fetch(quando, quando.start_with?('sem_conexao') ? '_espera' : '')
    valores = valores_de_aceitar(atual)
    janela('aceitar', { 'titulo' => t('aceitar.titulo', **valores), 'subtitulo' => t('aceitar.subtitulo'),
                        'itens' => itens_de_aceitar(quando, espera, valores), 'botao' => t('aceitar.botao') },
           ->(agora) { t("aceitar.registro#{espera}", **valores, **registro_de(agora)) }, atual)
  end

  # O que a janela de aceitar preenche: o nome, o preço e as datas.
  def valores_de_aceitar(atual)
    cobra = cobra_desde(atual)
    { nome: @nome, preco: Texto.preco(preco), cobra: data(cobra), fim_mes: data((cobra >> 1) - 1),
      fim_gratis: data(atual.ultimo_dia_gratis), atende_ate: atual.parada && data(atual.parada.atende_ate) }
  end

  # #3807: com a senha do Aggilizador recusada agora, a janela não promete uma data: a cobrança começa quando o agente
  # voltar a cotar, nunca antes do dia que ela valeria. O texto gravado no aceite é este.
  def chave_do_quando(atual)
    gratis = atual.situacao == Gratis::GRATIS
    return (atual.pausado? ? 'sem_conexao_pausa' : "sem_conexao#{'_gratis' if gratis}") if espera_conexao?(cobra_desde(atual))
    return 'dias_gratis' if gratis

    atual.pausado? ? 'pausa' : 'desfazer'
  end

  # Esperando o agente voltar a cotar: a condição vem primeiro, e parar antes da volta não fala em mês pago.
  def itens_de_aceitar(quando, espera, valores)
    itens = [item('aceitar.preco', **valores), item("aceitar.quando.#{quando}", **valores)]
    (espera.empty? ? itens : itens.reverse) << item("aceitar.parar#{'_espera' unless espera.empty?}", **valores)
  end

  def espera_conexao?(cobra)
    @chave == Gratis::COTACAO && Autonomia::Insurance::SenhaRecusada.cobra_desde(@account, cobra, fuso: Gratis.fuso_da_conta(@account)).nil?
  end

  def janela_de_parar(atual)
    return unless pode_parar?(atual)

    gratis = atual.situacao == Gratis::GRATIS
    ate = atende_ate(atual)
    valores = { nome: @nome, atende_ate: data(ate) }
    janela('parar', { 'titulo' => t(gratis ? 'parar.titulo_gratis' : 'parar.titulo', **valores), 'subtitulo' => nil,
                      'itens' => [item(chave_do_ate(atual, gratis, ate), **valores), item('parar.depois', **valores),
                                  item('parar.voltar', **valores)],
                      'botao' => t(gratis ? 'parar.botao_gratis' : 'parar.botao', **valores) },
           ->(agora) { t('parar.registro', **registro_de(agora)) }, atual)
  end

  # #3807: parar enquanto espera o agente voltar a cotar não fala em mês pago: nada foi cobrado desde a espera.
  def chave_do_ate(atual, gratis, ate)
    return 'parar.ate_gratis' if gratis

    ate <= atual.hoje && Gratis.cobra_desde_do(@account, @chave, atual.aceite).nil? ? 'parar.ate_espera' : 'parar.ate_pago'
  end

  # `conteudo`: título, subtítulo, itens e botão. A versão cobre a conta (a janela aberta numa não confirma em outra com
  # o mesmo texto, #3912), o que a pessoa lê para decidir e a última linha do registro: um pedido antigo (a nova
  # tentativa de um aceite que chega depois de outra pessoa parar) não desfaz o que veio depois dele, mesmo com o texto
  # igual; recebe 409 e a janela de agora. A linha do registro fica de fora: a hora dela muda a cada minuto, e a gravada
  # é a do toque.
  def janela(tipo, conteudo, registro, atual)
    ultima = (atual.aceite || atual.parada)&.id
    versao = "#{VERSAO}:#{tipo}:#{Digest::SHA256.hexdigest([@account.id, conteudo, ultima].to_json)[0, 16]}"
    conteudo.merge('versao' => versao, 'registro' => registro.call(Time.current), 'registro_do_toque' => registro)
  end

  # O texto guardado: o que a janela mostrou, com a linha do registro na hora do toque.
  def texto_gravado(janela)
    linhas = [janela['titulo'], janela['subtitulo'], *janela['itens'].map { |linha| "#{linha['titulo']}. #{linha['texto']}" },
              janela['registro_do_toque'].call(Time.current), janela['botao']]
    linhas.compact.join("\n")
  end

  def registro_de(agora)
    local = agora.in_time_zone(Gratis.fuso_da_conta(@account))
    { quem: @quem.to_s, data: data(local.to_date), hora: local.strftime(t('formato_hora')), conta: @account.name }
  end

  # Quem pode tocar em OK: os administradores da conta (sem os usuários de integração), para quem não administra saber
  # a quem pedir.
  def quem_resolve = self.class.quem_resolve(@account)

  def do_agente(agent) = [agent.account, Gratis.chave_do(agent) || raise(ArgumentError, 'agente sem plano de cobrança'), agent.name]

  def sem_agente(account, chave)
    raise ArgumentError, 'sem agente, só a Prospecção' unless chave == Gratis::PROSPECCAO

    [account, chave, Texto.t('nome', proprio: chave)]
  end

  # O texto da janela, com o da Prospecção quando é ela (#3912).
  def t(chave, **valores) = Texto.t(chave, proprio: proprio, **valores)
  def item(chave, **valores) = Texto.item(chave, proprio: proprio, **valores)
  def proprio = (@chave if @chave == Gratis::PROSPECCAO)
end
