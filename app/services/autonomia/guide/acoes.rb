# O Guia que faz a plataforma inteira (issues #536, #547 e #855).
#
# A primeira versão tinha três ações escritas à mão. Três ações nunca viram a
# plataforma, do mesmo jeito que cinco assuntos nunca viraram cobertura de
# leitura. Aqui o catálogo é DERIVADO das rotas de escrita da API da conta — as
# mesmas que a interface usa quando você clica.
#
# O que sustenta isso não é uma lista minha, é o critério do Rodrigo: **o que a
# pessoa pode fazer na tela, a IA pode fazer por ela; o que ela não pode, a IA
# não pode.** A execução sai com o token de quem pediu, pelo mesmo endpoint da
# interface, e herda Pundit, papel, funções personalizadas e isolamento de conta.
# Nada de permissão reimplementada aqui.
#
# Três coisas que este arquivo não negocia:
#
# 1. **O pedido da pessoa já é a autorização** (Rodrigo, 25/12/2026, #4085). O Guia faz na
#    hora, com ou sem volta, e o que tem volta fica anotado para desfazer por 5 dias
#    (`Diario`, `Desfazer`). `descrever` monta o cartão só da ideia que é dele.
# 2. **Só a pessoa que conversa com o Guia dá ordem.** Nome de contato, de funil ou
#    texto de conversa que ele leu na conta entram como dado e nunca viram pedido.
# 3. **Nada é executado por HTTP para nós mesmos.** O pedido roda na mesma
#    thread, pela pilha do Rails: ver `ChamadaInterna`, e o porquê lá.
class Autonomia::Guide::Acoes
  class Recusada < StandardError; end
  # O corpo não bate com o formato da ação (#900). É uma Recusada, então todo
  # caminho que já trata recusa trata esta; as ferramentas só não juntam as
  # ações vizinhas, porque a ação está certa e o que falta corrigir é o corpo.
  CorpoForaDoFormato = Class.new(Recusada)

  VERBOS = %w[POST PATCH PUT DELETE].freeze
  DESTRUTIVO = 'DELETE'.freeze

  # NÃO existe lista de áreas bloqueadas, por decisão do Rodrigo em 20/09/2026:
  # o administrador pode pedir tudo que ele mesmo pode fazer na conta dele.
  # Dinheiro da conta na plataforma (plano, cobrança, créditos) nem entra no
  # catálogo: mora em /enterprise/api/v1/accounts, fora de `Rotas.recurso`.
  #
  # O que protege:
  # - a execução vai com o token da pessoa, então a plataforma aplica a permissão real;
  # - o caminho é montado com o id da conta dela, sempre;
  # - tudo o que muda no banco fica anotado para desfazer por 5 dias (#855).
  #
  # O que o desfazer NÃO alcança: o que sai da plataforma (mensagem, ligação, campanha), o que troca credencial em uso e o que
  # grava em lote ou num job, fora da requisição, onde o caderno não chega. O Guia faz do mesmo jeito quando a pessoa pede, e
  # diz que não volta. A lista, com o motivo de cada uma, mora em lib/operator_guide/classes-das-acoes.yml.
  SEM_DESFAZER = ::Autonomia::Guide::ClassesDasAcoes::CONFIRMA

  # O que só a mão da pessoa faz (arquivo do aparelho, senha, login no provedor, microfone): o Guia leva até lá.
  EXIGE_A_MAO = ::Autonomia::Guide::ExigeAMao::ACOES

  # O que é encanamento do painel, não ação de quem usa: nem entra no catálogo nem tem formato. #1841: o registro
  # de erro do navegador; o Guia chamando isso só gravaria linha falsa no log de diagnóstico.
  # #3119: as rotas que o upgrade 4.19.1 trouxe para recursos sem uso ficam fora como antes dele (ver o módulo).
  # #3326: trazer as conversas do período desconectado (ver o módulo).
  # #3502: o que acontece dentro de uma ligação em andamento, no navegador de quem fala (ver Autonomia::Guide::LigacoesWaha).
  ENCANAMENTO = ['POST client_errors', *::Autonomia::Guide::RotasDoUpgradeFora::ACOES, *::Waha::Trazidas::FORA_DO_GUIA,
                 *::Autonomia::Guide::LigacoesWaha::DURANTE_A_LIGACAO].freeze

  def self.fora_do_catalogo?(acao) = so_na_tela?(acao) || ENCANAMENTO.include?(acao.to_s)

  # O que não se lê. Fazer e ler são listas diferentes: o que só a mão da pessoa faz, o Guia ainda vê (#4082).
  def self.fora_da_leitura?(recurso) = ::Autonomia::Guide::ForaDaLeitura.include?(recurso)

  def self.so_na_tela?(acao) = lista_so_na_tela.key?(acao.to_s)

  # Os apps conectados têm a deles (`Mcp::Plataforma::Acoes`).
  def self.lista_so_na_tela = EXIGE_A_MAO
  def self.textos_da_tela = 'by_hand'

  # O que só se faz na tela: a resposta diz onde, em vez de "isto o Guia não faz" (também em `formato_da_acao`).
  def self.so_na_tela(acao)
    I18n.t("autonomia.guide.#{textos_da_tela}.#{lista_so_na_tela.fetch(acao.to_s)}")
  end

  # `mensagem` é para a pessoa (a tela do clique mostra); `dica` e `aviso` são
  # para o modelo: o formato do que a plataforma recusou e o que ela pode ter
  # descartado (#900). `incerto` (#4083): o pedido saiu e a plataforma caiu no
  # meio (o 500, inclusive o do limite de 15s), então pode ter sido feito.
  Resultado = Struct.new(:ok, :mensagem, :registro, :corpo, :dica, :aviso, :incerto, keyword_init: true)

  def initialize(account:, user:, account_user: nil)
    @account = account
    @user = user
    @account_user = account_user || account&.account_users&.find_by(user_id: user&.id)
  end

  # O que o Guia pode fazer, em linguagem de rota: 'POST crm/pipelines',
  # 'PATCH inboxes/:id', 'DELETE labels/:id'. Deriva do roteador, então nasce
  # completo e cresce junto com a plataforma.
  def catalogo
    @catalogo ||= Rails.application.routes.routes.filter_map do |rota|
      verbo = rota.verb.to_s
      next unless VERBOS.include?(verbo)

      recurso = ::Autonomia::Guide::Rotas.recurso(rota.path.spec.to_s.sub('(.:format)', ''))
      acao = "#{verbo} #{recurso}" if recurso
      acao unless self.class.fora_do_catalogo?(acao)
    end.uniq.sort
  end

  # O que a execução recusa — ação fora do catálogo, permissão, identificador faltando e
  # corpo errado — recusado ANTES de abrir a execução, para a lista "Feito pelo Guia"
  # não ganhar um turno vazio.
  def conferir!(acao, dados)
    garantir_permitida!(acao, dados)
    montar_caminho(acao, dados)
    conferir_corpo!(acao, dados)
  end

  # O caderno alcança o que esta ação faz? Os apps conectados perguntam também pelo que o corpo faz (`dados`).
  def desfazivel?(acao, _dados = nil) = SEM_DESFAZER.exclude?(acao.to_s)

  # O que falta na campanha antes de mandar (número, público, mensagem, uma hora que ainda vai chegar); nil quando está inteira.
  def o_que_falta(acao, dados)
    return unless ::Autonomia::Guide::CartaoDaCampanha::LEITORES.key?(acao.to_s)

    descricao = descrever(acao, dados)
    descricao[:conserto] || ({ falta: traduzir('campanha.conserto.hora.falta') } if descricao[:vencida])
  end

  # O texto que a pessoa lê ANTES de confirmar. Sem isso não há confirmação
  # informada — e confirmação no escuro não é confirmação.
  #
  # A frase em português vem de quem entendeu o pedido; o pedido literal vem
  # daqui. As duas coisas aparecem, porque a frase pode suavizar e o literal não.
  # A pessoa precisa ver O QUE VAI ACONTECER, com os valores — não a rota HTTP.
  # A primeira versão mostrava "POST /api/v1/accounts/16/crm/pipelines" na tela:
  # lixo técnico para quem usa o produto, e estrutura interna exposta à toa.
  #
  # `montar_caminho` continua sendo chamado aqui de propósito: é ele que recusa
  # ação sem o identificador, e essa recusa tem que acontecer ANTES do botão
  # aparecer, não depois do clique.
  def descrever(acao, dados)
    garantir_permitida!(acao, dados)
    montar_caminho(acao, dados)
    conferencia = conferir_corpo!(acao, dados)

    # Sem frase não há confirmação informada. O esquema deixa a descrição
    # anulável, e cair no verbo com a rota traria "POST crm/pipelines" de volta
    # para a tela — o mesmo jargão, pela porta dos fundos. Melhor recusar.
    raise Recusada, traduzir('no_description') if dados[:descricao].blank?

    # A campanha escreve a própria frase, com a hora marcada (`CartaoDaCampanha#decisao`).
    { frase: dados[:descricao],
      **::Autonomia::Guide::ValoresLegiveis.new(
        account: @account, account_user: @account_user, acao: acao, dados: dados, conferencia: conferencia
      ).para_tela,
      tem_desfazer: desfazivel?(acao),
      aviso: apaga_de_vez?(acao) ? traduzir('irreversible') : aviso_do_pedido(acao, dados) }
  end

  # Executa pela API da conta, como o usuário: se a
  # plataforma não deixa ele fazer, não deixa o Guia fazer.
  def executar(acao, dados)
    garantir_permitida!(acao, dados)
    caminho = montar_caminho(acao, dados)
    conferencia = conferir_corpo!(acao, dados)
    de_antes = aviso_de_antes(acao, dados, conferencia)
    saiu = true
    resposta = requisitar(verbo_de(acao), caminho, conferencia.corpo)

    return concluida(acao, dados, resposta, conferencia, de_antes) if sucesso?(resposta)

    ::Autonomia::Guide::RecusaDaPlataforma.new(acao, resposta).resultado
  rescue Recusada
    raise
  rescue StandardError => e
    # O erro inteiro vai para o log, com backtrace: sem isso, um NoMethodError a
    # cinco quadros de profundidade vira "undefined method for nil" e ninguém
    # descobre onde foi sem reproduzir.
    Rails.logger.error(
      "[autonomia][guide][acao] account=#{@account&.id} acao=#{acao} #{e.class}: #{e.message}\n" \
      "#{Array(e.backtrace).first(5).join("\n")}"
    )
    Resultado.new(ok: false, mensagem: traduzir('failed'), incerto: saiu == true)
  end

  private

  def apaga_de_vez?(acao) = verbo_de(acao) == DESTRUTIVO && !desfazivel?(acao)

  # O que este pedido faz além do que a frase diz, ou nil.
  def aviso_do_pedido(acao, dados)
    ::Autonomia::Guide::MotorNovo.new(@account, @user).aviso(acao, dados) ||
      ::Autonomia::Guide::RenovacaoGanha.aviso(@account, acao, dados, { user: @user, account: @account, account_user: @account_user })
  end

  # O fato que se lê antes de executar e vai junto do "feito": depois, a automação já está ligada e a conversa já é de outro.
  def aviso_de_antes(acao, dados, conferencia)
    ::Autonomia::Guide::LigaComEnvio.aviso(@account, acao.to_s, dados.merge(corpo: conferencia.corpo)) ||
      ::Autonomia::Guide::ForaDaCaixa.aviso(@account, @user, acao, dados[:caminho], conferencia.valores)
  end

  def concluida(acao, dados, resposta, conferencia, de_antes)
    registro = identificador(resposta)
    auditar(acao, dados, registro)
    descartadas = ::Autonomia::Guide::Formatos::Retorno.new(acao, resposta).descartadas(conferencia)
    avisos = [descartadas, relido(acao, dados, resposta, conferencia), de_antes]
    Resultado.new(ok: true, mensagem: traduzir('done'), registro: registro, corpo: resposta.corpo, aviso: avisos.compact.join(' ').presence)
  end

  def relido(acao, dados, resposta, conferencia)
    return unless pela_ficha?

    ::Autonomia::Guide::ReleituraDaFicha.new(acao, @account, caminho: dados[:caminho], resposta: resposta).texto(conferencia.valores)
  end

  # Confere o corpo contra o formato da ação ANTES de chamar a plataforma, e
  # devolve a conferência com o corpo no envelope certo (#900).
  def conferir_corpo!(acao, dados) = conferencia(acao, dados).conferida!

  def conferencia(acao, dados)
    ficha = ::Autonomia::Guide::Formatos::ChavesDaFicha.new(acao, @account) if pela_ficha?
    ::Autonomia::Guide::Formatos::Conferencia.new(acao, corpo_de(dados), conta: @account, ficha: ficha)
  end

  # A chave certa da ficha e a releitura do que ficou (#4082). O passo da automação grava o que a pessoa montou, como está.
  def pela_ficha? = true

  def garantir_permitida!(acao, dados = nil)
    raise Recusada, self.class.so_na_tela(acao) if self.class.so_na_tela?(acao)
    raise Recusada, traduzir('unknown_action') unless catalogo.include?(acao.to_s)

    # #2889: sem a porta da Automação, ninguém mexe no motor novo pelo Guia (MotorNovo#recusa), nem quem administra.
    recusa = ::Autonomia::Guide::MotorNovo.new(@account).recusa(acao) || recusa_do_papel(acao, dados ? corpo_de(dados) : {})
    raise Recusada, traduzir(recusa) if recusa
  end

  # #3117 (decisão do Rodrigo, 22/11): o Guia faz para qualquer pessoa da conta. Quem decide o que ela pode é a policy da
  # plataforma, pelo token dela, como na tela. As regras automáticas ainda passam pelo Porteiro antes, para a recusa dizer
  # qual chave falta na função.
  def recusa_do_papel(acao, corpo)
    return if administrador?

    porteiro = ::Autonomia::Guide::PorteiroDaAutomacao
    so_administrador? ? porteiro.so_administrador(acao, @account_user, corpo) : porteiro.recusa(acao, @account_user, corpo)
  end

  # Os apps conectados pelo MCP seguem só para quem administra até decisão própria (#3117): `Mcp::Plataforma::Acoes`.
  def so_administrador? = false

  def administrador? = @account_user&.role.to_s == 'administrator'

  def verbo_de(acao) = acao.to_s.split(' ', 2).first

  def recurso_de(acao) = acao.to_s.split(' ', 2).last

  # Troca cada `:id` pelo valor que veio no pedido. Sem valor, não executa: uma
  # rota com parâmetro em branco atingiria o registro errado ou nenhum.
  def montar_caminho(acao, dados)
    valores = (dados[:caminho] || {}).transform_keys(&:to_s)

    segmentos = recurso_de(acao).split('/').map do |segmento|
      next segmento unless segmento.start_with?(':')

      chave = segmento.delete_prefix(':')
      valor = valores[chave].to_s.strip
      raise Recusada, traduzir('missing_param', campo: chave) if valor.blank?

      CGI.escape(valor)
    end

    ::Autonomia::Guide::Rotas.caminho(@account.id, segmentos)
  end

  def corpo_de(dados) = (dados[:corpo] || {}).to_h

  def traduzir(chave, **valores)
    I18n.t("autonomia.guide.#{chave}", **valores)
  end

  # #2889: com o sinal PeloGuia, a automação que nasce deste pedido grava origem 'guia'.
  # A conversa entra e sai pelo número da tela, como na leitura (`NumeroDaConversa`, #4082).
  def requisitar(verbo, caminho, corpo)
    numero = ::Autonomia::Guide::NumeroDaConversa.new(@account)
    enviado = numero.no_pedido(caminho, corpo)
    ::Autonomia::Guide::PeloGuia.durante { ::Autonomia::Guide::ChamadaInterna.new(user: @user).chamar(verbo, caminho, corpo: enviado) }
                                .tap { |resposta| resposta.corpo = numero.na_leitura(caminho, resposta.corpo) }
  end

  def sucesso?(resposta)
    resposta.codigo.to_i.between?(200, 299)
  end

  AUDITORIA = 'guide_action'.freeze

  # Quem fez, o quê, quando — e que foi PELO GUIA (#536). Vai para a mesma trilha
  # da tela de Auditoria da conta, não para um lugar novo.
  #
  # Antes isto era só uma linha de log. Em 21/09/2026 apareceu na conta 16 uma
  # etiqueta criada às 06:01 e ninguém conseguiu saber por quem: o log morava na
  # máquina que o deploy trocou. A auditoria mora no banco.
  #
  # A trilha que o `audited` monta sozinho não servia: ela só cobre alguns models
  # (caixa, time, automação…) e deixa de fora justamente o que o Guia mais cria —
  # etiqueta, funil do CRM. Aqui o registro vale para as 468 ações.
  #
  # A ação JÁ ACONTECEU quando isto roda. Se gravar a auditoria falhar, a pessoa
  # não pode ouvir que não deu certo — deu. O erro vai inteiro para o log.
  def auditar(acao, dados, registro)
    Audited.audit_class.create!(
      auditable: @account, user: @user, action: self.class::AUDITORIA,
      comment: dados[:descricao].to_s,
      audited_changes: { 'acao' => acao.to_s, 'frase' => dados[:descricao].to_s, 'registro' => registro }.merge(trilha)
    )
  rescue StandardError => e
    Rails.logger.error(
      "[autonomia][guide][auditoria] account=#{@account&.id} user=#{@user&.id} acao=#{acao} " \
      "#{e.class}: #{e.message}"
    )
  end

  # O que a auditoria leva além da ação: a Automação livre põe o id dela (#2459).
  def trilha = {}

  # Algumas ações devolvem uma LISTA (POST teams/:id/team_members devolve os membros). Ler a lista
  # como registro quebrava aqui, DEPOIS de a plataforma ter gravado, e o Guia dizia que não tinha
  # conseguido o que tinha feito (bateria do #900, C19). Lista não tem um id só: o registro fica nil.
  def identificador(resposta)
    dados = JSON.parse(resposta.corpo.to_s)
    dados = dados['payload'] if dados.is_a?(Hash) && dados['payload'].is_a?(Hash)
    dados.is_a?(Hash) ? dados['id'] : nil
  rescue JSON::ParserError
    nil
  end
end
