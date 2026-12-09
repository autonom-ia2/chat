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
# 1. **O que não tem volta pede confirmação; o resto tem desfazer.** Desde a
#    #855 o Guia executa direto e anota tudo para desfazer por 5 dias
#    (`Diario`, `Desfazer`). As ações de `SEM_DESFAZER` continuam passando por
#    `descrever` e pelo clique em Confirmar.
# 2. **A proposta nasce só do que a pessoa escreveu.** Nome de contato, de funil
#    ou texto de conversa que o Guia leu na conta entram como dado e nunca viram
#    ordem — a montagem do pedido é feita em EscolhaDaAcao, a partir da mensagem.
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
  # A lista abaixo é o que o desfazer NÃO alcança, decidido com o Rodrigo em
  # 02/10/2026: o que sai da plataforma (mensagem, ligação, campanha — inclusive
  # o WhatsApp oficial, que a Meta cobra do cliente), o que troca credencial em
  # uso e o que grava em lote fora da requisição (importação, ação em massa,
  # macro), onde o caderno não chega. Apagar caixa, empresa, conversa,
  # time, portal, SLA ou etiqueta também entra: a plataforma termina essas
  # exclusões num job (`DeleteObjectJob`, `dependent: :destroy_async`,
  # `Labels::RemoveAssociationsJob`), e o desfazer só traria de volta metade.
  # Para estas, a pessoa confirma antes. Apagar contato saiu daqui para
  # SO_NA_TELA (#2096, 23/10).
  SEM_DESFAZER = [
    'POST conversations',
    'POST conversations/:conversation_id/messages',
    # #3106 — a reação vai ao WhatsApp do cliente (WAHA): o desfazer apaga a linha, não a reação que ele já viu.
    'POST conversations/:conversation_id/messages/:id/retry', 'POST conversations/:conversation_id/messages/:id/reaction',
    'POST conversations/:conversation_id/contact_info_request',
    'POST contacts/:id/call', 'POST conversa_canal/reacoes',
    'POST whatsapp_calls/initiate',
    'POST campaigns',
    'POST whatsapp_api_campaigns',
    'POST whatsapp_api_campaigns/:id/resume',
    'POST email_campaigns/campaigns/:id/send_now',
    'POST email_campaigns/campaigns/:id/schedule',
    'POST email_campaigns/campaigns/:id/resume',
    'POST portals/:id/send_instructions',
    'POST crm/integration_tokens/:id/rotate',
    'POST agent_bots/:id/reset_access_token',
    'POST agent_bots/:id/reset_secret',
    'POST inboxes/:id/reset_secret',
    # #2889 — desfazer o desligar religaria a automação sem "assumir e religar". Ligar é "assumir": ela passa a agir
    # com os direitos de quem ligou, na versão que a pessoa viu (versao_id); por isso o Guia só liga com o cartão.
    'POST autonomia/automacoes/:id/trocar_segredo_do_webhook', 'POST autonomia/automacoes/:id/desligar',
    # #2499 F6.3 — parar só neste card fecha as execuções abertas, que não reabrem: o card só volta a ter a automação
    # quando entrar de novo na etapa.
    'POST autonomia/automacoes/:id/ligar', 'POST crm/cards/:card_id/automacoes/:id/parar',
    'POST inboxes/:id/rotate_hmac_token',
    'PUT inboxes/:id/whatsapp_business_management_token',
    'POST contacts/import',
    'POST data_imports/:id/start',
    'POST campaign_imports/:id/confirm', 'POST contact_imports/:id/confirm',
    # #2894 — criar cards e etiquetar as pessoas marcadas na Lista de Relacionamentos também é ação em massa: grava em
    # muitas pessoas de uma vez, e cada card novo sai nos webhooks e nas automações do funil.
    'POST bulk_actions', 'POST relacionamentos/cards', 'POST relacionamentos/etiqueta',
    'POST captain/bulk_actions',
    'POST macros/:id/execute',
    'DELETE inboxes/:id',
    'DELETE companies/:id',
    'DELETE conversations/:id',
    'DELETE teams/:id', 'DELETE portals/:id',
    'DELETE sla_policies/:id',
    # #858 — resolver um caso parado do Decisor retoma a automação num job, que pode mandar mensagem
    # ou mover card fora do caderno. (A conversa com o Guia saiu do catálogo: D3, #933.)
    # #936 — começar e seguir uma tarefa longa soltam lotes em centenas de registros: só a pessoa autoriza.
    'DELETE labels/:id', 'POST autonomia/decisoes/:id/resolver', 'POST autonomia/tarefas/:id/comecar', 'POST autonomia/tarefas/:id/seguir',
    # #1034 — trocar o token de anúncios da Meta troca credencial em uso e solta a resolução retroativa num job.
    'PUT crm/meta_ads_connection', 'PATCH crm/meta_ads_connection',
    # #1047 — escolher a conta troca de onde a plataforma lê e atribui o usuário do sistema na Meta; avisar a
    # Meta grava etapas do funil e liga envio de eventos para fora; destinos mudam a configuração da conexão.
    'POST crm/meta_ads_connection/selection', 'PATCH crm/meta_ads_connection/funnel',
    'PATCH crm/meta_ads_connection/destinations',
    # #1069 — entrar com o Facebook grava uma credencial nova da Meta e troca de onde a plataforma lê.
    'POST crm/meta_ads_connection/facebook_login',
    # #1809 — "Excluir para sempre" da Lixeira do e-mail apaga a conversa pelo DeleteObjectJob, como o DELETE da conversa.
    'DELETE conversa_canal/pastas_do_email/:conversation_id',
    # #2084 — "Este contato é" fora do funil expira as sugestões de card do contato e, com arquivar_cards, arquiva os
    # cards abertos dele em lote: o desfazer do Guia não alcança isso.
    # #2414 F1.3 — a cópia de uma regra nasce ligada (o `active` vem junto), então passa a agir sozinha: confirma.
    'PUT crm/contacts/:contact_id/relacao', 'POST automation_rules/:automation_rule_id/clone'
    # #2896 — e toda escrita da conferência de "Trazer minha lista" (`Relacionamentos::Trazer::Trazer::SEM_DESFAZER_DO_GUIA`):
    # ela grava com update_all, anexo e job, onde o caderno não chega.
    # #3106 — e o que manda dado para fora da conta ou dá acesso a alguém (`SaiDaPlataforma::ACOES`).
  ].concat(::Relacionamentos::Trazer::Trazer::SEM_DESFAZER_DO_GUIA, ::Autonomia::Guide::SaiDaPlataforma::TODAS).freeze

  # O que só a pessoa faz, na tela, e por isso nem entra no catálogo (nem com confirmação). #1586: o aceite do dono
  # para o sistema criar modelos da Meta vale pelo texto exato do aviso que a tela mostra e o registro grava; uma
  # proposta do Guia não mostra esse texto. Vale para o catálogo e para o formato (`Formatos::RotasDeEscrita`).
  # A chave é a resposta que o Guia dá ao pedido (autonomia.guide.only_on_screen.*), com o caminho da tela.
  # #2096: excluir de vez (card, funil e os cards do contato) exige que a pessoa digite a confirmação; uma proposta do Guia
  # a preencheria sozinha. Excluir o contato também só na tela (decisão do Rodrigo, 23/10): com a flag crm_arquivados,
  # ela anonimiza os cards dele e cancela as reuniões futuras, com aviso ao cliente.
  # #2894: apagar as pessoas marcadas na Lista de Relacionamentos é excluir contato, em lote: também só na tela
  # (`Relacionamentos::Apagar::SO_NA_TELA_DO_GUIA`).
  # #2858 F7 (revisor, 12/11): o Experimente da vitrine e a leitura do pedido dele (`FerramentasProntas::SO_NA_TELA_DO_GUIA`).
  # #2897: guardar e tirar o PDF de um seguro é envio de arquivo, e o link do PDF é assinado: os três só na tela
  # (`Carteira::Pdf::SO_NA_TELA_DO_GUIA`). As listas dos módulos se juntam em `SoNaTelaDosModulos`.
  SO_NA_TELA = { 'POST whatsapp_template_consent' => 'whatsapp_template_consent', 'DELETE contacts/:id' => 'contact_delete' }
               .merge(['POST crm/cards/permanent_delete', 'POST crm/pipelines/:id/permanent_delete',
                       'POST crm/contacts/:contact_id/permanent_delete'].index_with('crm_permanent_delete'))
               .merge(::Autonomia::Guide::SoNaTelaDosModulos::ACOES).freeze

  # O que é encanamento do painel, não ação de quem usa: nem entra no catálogo nem tem formato. #1841: o registro
  # de erro do navegador; o Guia chamando isso só gravaria linha falsa no log de diagnóstico.
  # #3119: as rotas que o upgrade 4.19.1 trouxe para recursos sem uso ficam fora como antes dele (ver o módulo).
  # #3326: trazer as conversas do período desconectado (ver o módulo).
  # #3408: a lupa dentro da conversa (ver o serviço).
  # #3502: a ligação da caixa WAHA pelo painel. Atender precisa do microfone de quem está na tela, e a chave reinicia
  # a sessão do WhatsApp da caixa: as duas ficam com a pessoa, na tela. #3508: "Tentar de novo" o resumo gasta a IA paga
  # da conta, então também só pelo botão da ligação. #3509: ligar para o cliente também abre o microfone de quem está na
  # tela; o limite da caixa fica na aba dela. #3564: cancelar antes de ligar é o botão do cartão dessa mesma ligação.
  # #3530: "Deixar com Bia" passa a ligação que está tocando para a agente de IA, também só na tela; "Avisar o
  # administrador", na linha da ligação que a agente não pôde atender, também.
  LIGACOES_WAHA = [*%w[accept reject terminate audio_token resumir agente avisar_admin].map { |acao| "POST waha_calls/:id/#{acao}" },
                   'GET waha_calls/ativa', 'GET waha_calls/chave', 'PATCH waha_calls/chave',
                   'POST waha_calls', 'POST waha_calls/desistir', 'GET waha_calls/destino', 'PATCH waha_calls/limite'].freeze
  FORA_DO_GUIA = ['POST client_errors', *::Autonomia::Guide::RotasDoUpgradeFora::ACOES, *::Waha::Trazidas::FORA_DO_GUIA,
                  *::SearchService::MensagensDaConversa::FORA_DO_GUIA, *LIGACOES_WAHA].freeze

  def self.fora_do_catalogo?(acao) = SO_NA_TELA.key?(acao.to_s) || FORA_DO_GUIA.include?(acao.to_s)

  # O que só se faz na tela: a resposta diz onde, em vez de "isto o Guia não faz" (também em `formato_da_acao`).
  def self.so_na_tela(acao)
    I18n.t("autonomia.guide.only_on_screen.#{SO_NA_TELA.fetch(acao.to_s)}")
  end

  # `mensagem` é para a pessoa (a tela do clique mostra); `dica` e `aviso` são
  # para o modelo: o formato do que a plataforma recusou e o que ela pode ter
  # descartado (#900).
  Resultado = Struct.new(:ok, :mensagem, :registro, :corpo, :dica, :aviso, keyword_init: true)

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

  # O que a execução DIRETA (sem clique) recusa — ação fora do catálogo,
  # identificador faltando e o que não tem volta — recusado
  # ANTES de abrir a execução, para a lista "Feito pelo Guia" não ganhar um turno
  # vazio. O que não tem volta fica aqui, e não só na ferramenta (#856): qualquer
  # caminho que execute pelo turno passa por este ponto, e a confirmação não
  # pode depender de quem chamou lembrar dela.
  def conferir!(acao, dados)
    garantir_permitida!(acao, dados)
    raise Recusada, traduzir('needs_confirmation') unless desfazivel?(acao, dados)

    montar_caminho(acao, dados)
    conferir_corpo!(acao, dados)
  end

  # Tem desfazer? Então o Guia executa direto; se não, a pessoa confirma. Sem `dados`, responde pela
  # ação só (o formato da ação não tem corpo); com eles, também pelo que o corpo faz.
  # O corpo também conta pelo esquema: o que cai num nó `x-sem-volta` (regra que manda mensagem) confirma.
  def desfazivel?(acao, dados = nil)
    # O que o pedido faz também pode não ter volta: ligar o Decisor, ajustar automação ligada, trocar credencial (PeloQueFaz).
    SEM_DESFAZER.exclude?(acao.to_s) &&
      !::Autonomia::Guide::PeloQueFaz.sem_volta?(@account, acao.to_s, dados, dados && conferencia(acao, dados))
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

    { frase: dados[:descricao],
      **::Autonomia::Guide::ValoresLegiveis.new(account: @account, acao: acao, dados: dados, conferencia: conferencia).para_tela,
      aviso: (verbo_de(acao) == DESTRUTIVO ? traduzir('irreversible') : ::Autonomia::Guide::MotorNovo.new(@account, @user).aviso(acao, dados)) }
  end

  # Executa pela API da conta, como o usuário: se a
  # plataforma não deixa ele fazer, não deixa o Guia fazer.
  def executar(acao, dados)
    garantir_permitida!(acao, dados)
    caminho = montar_caminho(acao, dados)
    conferencia = conferir_corpo!(acao, dados)
    resposta = requisitar(verbo_de(acao), caminho, conferencia.corpo)

    return concluida(acao, dados, resposta, conferencia) if sucesso?(resposta)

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
    Resultado.new(ok: false, mensagem: traduzir('failed'))
  end

  private

  def concluida(acao, dados, resposta, conferencia)
    registro = identificador(resposta)
    auditar(acao, dados, registro)
    Resultado.new(ok: true, mensagem: traduzir('done'), registro: registro, corpo: resposta.corpo,
                  aviso: ::Autonomia::Guide::Formatos::Retorno.new(acao, resposta).descartadas(conferencia))
  end

  # Confere o corpo contra o formato da ação ANTES de chamar a plataforma, e
  # devolve a conferência com o corpo no envelope certo (#900).
  def conferir_corpo!(acao, dados) = conferencia(acao, dados).conferida!
  def conferencia(acao, dados) = ::Autonomia::Guide::Formatos::Conferencia.new(acao, corpo_de(dados), conta: @account)

  def garantir_permitida!(acao, dados = nil)
    raise Recusada, so_na_tela(acao) if SO_NA_TELA.key?(acao.to_s)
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

  def so_na_tela(acao) = self.class.so_na_tela(acao)

  def traduzir(chave, **valores)
    I18n.t("autonomia.guide.#{chave}", **valores)
  end

  # #2889: com o sinal PeloGuia, a automação que nasce deste pedido grava origem 'guia'.
  def requisitar(verbo, caminho, corpo)
    ::Autonomia::Guide::PeloGuia.durante { ::Autonomia::Guide::ChamadaInterna.new(user: @user).chamar(verbo, caminho, corpo: corpo) }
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
