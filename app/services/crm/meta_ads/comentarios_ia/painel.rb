# IA cuida dos comentários (#2212, B1/B2): o que a tela do cuidado mostra e o que ela grava, para um post do Seus posts
# ou um anúncio. O contrato está em docs/audit/2026-10-30-2212-contrato-api.md.
#
# - O cuidado (Crm::MetaAdsCommentCare) guarda o que o dono escreveu: a mensagem do privado, para quem ela vai, nas
#   palavras dele, e as frases públicas, no idioma da tela. O servidor não monta frase.
# - O resto é lido na hora: os comentários do alvo (Fonte, ao vivo, nunca gravados) e o que a IA fez com cada um
#   (Crm::MetaAdsCommentAction, actor 'ai'). Recebeu no privado e respondeu: pelas conversas que nasceram do cuidado.
# - "Esperando você" (`to_see`) é o que ficou com o dono, com o porquê: reclamação, privado recusado, privado recusado
#   por falta de permissão da Página (`no_permission`, #2307), privado que pode ter saído (a Meta não respondeu), não
#   cuidei (Meta ou IA fora do ar, teto do dia, sem certeza), mais de 7 dias,
#   era o caso do privado, mas ele não sai ali (`no_private`), não era o caso (a IA leu e não agiu), chegou antes de
#   ligar (`started_at`) ou chegou com o cuidado pausado (`paused`). O que chegou depois de ligar, com o cuidado ligado,
#   e a IA ainda não leu está na fila dela: não entra por ESPERA_DA_IA; depois, entra (`not_caught`, #2519).
#   "Escondi" (`hidden`): o que a IA escondeu.
# - Onde a IA responde e quem responde (#3306): `modes` ([] antes de ligar), `responders` e `agents` (Respondentes), e
#   `results.public`, quantas perguntas ela respondeu no próprio comentário. Com a resposta no comentário, o que o agente não
#   soube responder e o assunto do dono vêm como `kept`, não como `no_private`.
# - O recado pessoal de quem é próximo do dono vem como `close_person` (#4009), onde quer que o cuidado responda, também quando antes a
#   pessoa tinha pedido o material.
# - Quem pediu o material do post a um cuidado que só responde no comentário (#4039): `material`, e `can_turn_on_private` quando ligar o
#   privado resolve. Ligado o privado, `material_pending`, com o "Chamar no privado"; pausado, `material_paused`; passados os 7 dias,
#   `material_older`.
# - O limite de mensagens por hora da Meta (#4010, EsperaDoLimite): `queue`, quem espera a vez e o "Tentar de novo" em andamento.
#   Quem está na fila não está com o dono; se os 7 dias passam antes da vez, passa a estar (`expired`).
# - Como o privado chega (#3306): direto, com convite para seguir ou só para quem segue, com link e arquivo (EntregaNoPainel).
# - Cada item diz se dá para escrever no Direct agora (`direct_open`), se a IA já leu o comentário (`read`) e se ele espera o dono agora
#   (`waiting`, QuemEspera). Quem a equipe já atendeu
#   por lá não está mais com o dono (#4059, NoDirect).
# - "Ler e mandar": uma vez por cuidado ligado (trava atômica em `read_old_at`), o LerAntigosJob põe os comentários de
#   até 7 dias que chegaram antes de ligar na fila do motor, como comentários novos. Quem não é o caso fica com o dono.
class Crm::MetaAds::ComentariosIa::Painel # rubocop:disable Metrics/ClassLength -- no teto (175) antes do #2307; a entrega (#3306) mora no EntregaNoPainel
  class Error < StandardError
    attr_reader :code

    def initialize(code)
      @code = code
      super
    end
  end

  STATUSES = %w[on paused].freeze
  MOTIVO_DA_ACAO = {
    'to_you' => 'complaint', 'private_reply_failed' => 'failed', 'private_reply_unsure' => 'unsure',
    'kept_for_owner' => 'no_private', 'ai_unread' => 'unread', 'private_reply_already' => 'already_sent',
    'private_reply_expired' => 'expired'
  }.freeze

  # Com a resposta no comentário (#3306), "era o caso do privado, mas ele não sai" não explica por que ficou com o dono.
  FICOU_COM_O_DONO = 'kept'.freeze

  # O privado recusado porque a Página não tem a permissão (#2307): a tela diz isso, não "não consegui".
  SEM_PERMISSAO = 'no_permission'.freeze
  # O que a IA decide quando o privado do cuidado é para aquela pessoa (#4039).
  RECEBEM_O_PRIVADO = ['private', 'price', Crm::MetaAds::ComentariosIa::Classificador::PEDIU_O_MATERIAL].freeze

  REGISTRO = Crm::MetaAds::ComentariosIa::Registro
  MARCA = Crm::MetaAds::ComentariosIa::MarcaDoPedido
  # As marcas nossas em `ai_reason` que mudam o que a tela oferece (#4039).
  MARCAS = [REGISTRO::DESLIGADO_NA_FILA, REGISTRO::PROXIMA_NA_FILA, MARCA::DE_NOVO, MARCA::PRIMEIRA].freeze

  # Quanto o comentário espera na fila da IA antes de vir para o dono, no "Esperando você" (#2519).
  ESPERA_DA_IA = 10.minutes

  CARE_ID = Arel.sql("conversations.additional_attributes -> 'meta_ads_comment' ->> 'care_id'")
  SEM_RESULTADO = { sent: 0, replied: 0, public: 0 }.freeze

  # Recebeu no privado e respondeu, pelas conversas que nasceram do cuidado e que `user` vê
  # (Conversations::PermissionFilterService, como a contagem do Seus posts): a tela do cuidado e a lista do Seus posts.
  # Uma consulta por número, agrupada por cuidado: { care_id => { sent:, replied:, public: } }, com zero para quem não tem
  # nada. `public` (#3306) é do comentário, que não tem conversa: o número do próprio cuidado, igual para quem vê.
  def self.resultados(account, cares, user)
    enviadas = enviadas_vistas(account, Array(cares).map { |care| care.id.to_s }, user)
    sent = enviadas.group(CARE_ID).count
    replied = enviadas.where(respondeu.arel.exists).group(CARE_ID).count
    Array(cares).to_h do |care|
      [care.id, { sent: sent.fetch(care.id.to_s, 0), replied: replied.fetch(care.id.to_s, 0), public: care.public_answers_count }]
    end
  end

  # As conversas do privado dos cuidados `ids` que `user` vê. Também a lista do "no privado" em Agentes (NoPrivado,
  # #2481).
  def self.enviadas_vistas(account, ids, user)
    Conversations::PermissionFilterService.new(account.conversations, user, account, for_reading: true).perform
                                          .unscope(:order).where(CARE_ID.in(ids))
                                          .where("conversations.additional_attributes -> 'meta_ads_comment' ->> 'private_reply' = 'true'")
  end

  # EXISTS por conversa enviada: o índice de messages.conversation_id, sem varrer as mensagens da conta.
  def self.respondeu
    Message.unscope(:order).where(message_type: :incoming).where(Message.arel_table[:conversation_id].eq(Conversation.arel_table[:id]))
  end

  # O cuidado do alvo (Fonte.do_alvo), ou nil. O LerAntigosJob também o acha por aqui.
  def self.cuidado_do(account_id, alvo)
    alvo = alvo.to_h.stringify_keys
    Crm::MetaAdsCommentCare.find_by(account_id: account_id, target_kind: alvo['kind'], target_id: target_id_do(alvo))
  end

  def self.target_id_do(alvo)
    alvo['kind'] == 'post' ? alvo['post_id'].to_s : alvo['ad_id'].to_s
  end

  # alvo: { 'kind' => 'post', 'perfil', 'post_id', 'networks', 'inbox_id' } ou { 'kind' => 'ad', 'ad_id', 'networks', 'post_ids' }
  # (Fonte.do_alvo). `post_ids`: no anúncio, os posts do criativo (por onde chega o comentário sem o id do anúncio).
  # conversation_access: se quem abre a tela enxerga a conversa (o "Ver conversa" só vai quando sim). viewer: quem abre a
  # tela; os números contam só as conversas que ele vê.
  def initialize(account:, alvo:, fonte:, conversation_access:, viewer:)
    @account = account
    @viewer = viewer
    @alvo = alvo.to_h.stringify_keys
    @networks = Array(@alvo['networks'])
    @post_ids = Array(@alvo['post_ids']).map(&:to_s)
    @fonte = fonte
    @conversation_access = conversation_access
  end

  def payload
    acompanhar_o_criativo!
    lido = ler_os_comentarios
    return cuidado_payload.merge(status: lido[:status], unanswered: 0, older: 0, to_see: [], hidden: []) unless lido[:status] == 'ready'

    # #2522: no anúncio nas duas redes, a lista pode ser só a da rede que leu: a tela avisa qual faltou.
    # #4059: `unread_recent`, há comentários de até 7 dias que não foram lidos (LeituraEmPaginas#incompleta): a tela não diz que não há
    # mais ninguém. `read_until`: até que hora se leu, quando há mais do que o teto.
    lista = lista(lido)
    da_leitura = { network_status: lido[:status_das_redes], unread_recent: lido[:incompleta], read_until: lido[:lida_ate]&.iso8601 }
    cuidado_payload(lista[:to_see]).merge(lista, da_leitura)
  end

  # #4059: destas linhas (na forma da Fonte), os ids das que esperam o dono agora, pela régua da fila. Não lê a Meta: é a contagem da
  # lista de Seus posts, que já leu os comentários.
  def esperam(linhas)
    @so_guardado = true
    com_o_dono(linhas, acoes_da_ia(linhas.pluck(:id))).select { |item| item[:waiting] }.pluck(:id)
  end

  # escrita (#2458): { temas:, assunto_proibido:, tom: } do passo 2, só os que vieram: o que não veio fica como estava.
  # quem (#3306): { modes:, agent_id: } e como o privado chega (ComoEntregaOPrivado), também só os que vieram. Sem o privado,
  # a mensagem e o "para quem" são dispensados.
  def salvar!(message:, para_quem:, phrases:, status:, user:, escrita: {}, quem: {}) # rubocop:disable Metrics/ParameterLists -- passo 2 (#2458)
    raise Error, 'invalid_status' unless STATUSES.include?(status)
    raise Error, 'invalid_para_quem' if para_quem.to_s.strip.empty? && modos(quem).include?(Crm::MetaAdsCommentCare::NO_PRIVADO)

    gravar!({ network: rede_do_cuidado, post_ids: @post_ids, inbox_id: @alvo['inbox_id'] || cuidado&.inbox_id, message: message.to_s.strip.presence,
              para_quem: para_quem.to_s.strip, phrases: Array(phrases).map(&:to_s), status: status, **quem,
              **Crm::MetaAds::ComentariosIa::Escrita.do_passo_2(@account, escrita) }, user)
  end

  # Onde a IA responde: o que veio da tela, o gravado ou, no cuidado novo sem escolha, só o privado, como sempre foi.
  def modos(quem)
    quem[:modes] || cuidado&.modes || [Crm::MetaAdsCommentCare::NO_PRIVADO]
  end

  # Só uma chamada acha `read_old_at` vazio e o marca (duas abas, duplo clique): a outra recebe `already_read`. Se a Meta
  # não responde, o LerAntigosJob solta a marca para o dono tentar de novo.
  def ler_antigos!
    raise Error, 'not_on' unless cuidado&.status == 'on'

    agora = Time.current
    marcou = Crm::MetaAdsCommentCare.where(id: cuidado.id, status: 'on', read_old_at: nil)
                                    .update_all(read_old_at: agora, updated_at: agora) # rubocop:disable Rails/SkipsModelValidations
    raise Error, 'already_read' unless marcou == 1

    cuidado.reload
    enfileirar_ler_antigos!
  end

  # #3489: o privado do agente num comentário que ficou com o dono, pelo botão do cartão. A tela pode estar velha: o comentário é
  # lido de novo, e o motivo de ele estar com o dono vale como agora (PrivadoDoDono). O envio roda no job; a tela lê o Painel
  # depois, e o resultado é o que o comentário mostrar então.
  def mandar_privado!(comment_id)
    linha = linha_do_dono(comment_id.to_s)
    conferir_o_privado!(linha)
    travar_o_privado!(linha)
    Crm::MetaAds::ComentariosIa::MandarPrivadoJob.perform_later(comentario_do_job(linha), cuidado.id)
  rescue StandardError
    destravar_o_privado(linha)
    raise
  end

  # #4010: "Tentar de novo" para todas as pessoas que o Instagram recusou e que ainda não ganharam uma segunda tentativa. Entram na
  # fila da caixa de uma vez, na ordem em que comentaram; quem manda é o job. Devolve quantas.
  def mandar_de_novo!
    mandar_a_todos!(:can_retry)
  end

  # #4039: "Mandar para as N pessoas" que pediram o material e ainda não receberam: uma mensagem por pessoa, a mesma fila. Quem pode
  # receber é visto agora, não o que a tela mostrava.
  def mandar_a_quem_pediu!
    mandar_a_todos!(:can_send_all, primeira: true)
  end

  # A fila recusou: a marca sai, para o botão voltar e o dono tentar de novo.
  def enfileirar_ler_antigos!
    Crm::MetaAds::ComentariosIa::LerAntigosJob.perform_later(@account.id, @alvo)
  rescue StandardError
    cuidado.update_columns(read_old_at: nil, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    raise
  end

  def cuidado
    return @cuidado if defined?(@cuidado)

    @cuidado = self.class.cuidado_do(@account.id, @alvo)
  end

  # #4010: o cuidado como está no banco agora, travado até o fim da transação de quem chama; nil sem ele. A trava do alvo vale também para o
  # que ainda não tem cuidado, e não depende da Meta (Venda.travar!).
  def travar_o_cuidado!
    Crm::MetaAds::ComentariosIa::Venda.travar!("#{@account.id}/#{target_kind}/#{target_id}")
    @cuidado = self.class.cuidado_do(@account.id, @alvo)&.lock!
  end

  # #4010: a caixa do Instagram deste post ou anúncio, onde a venda acontece; nil sem ela. O cuidado de um anúncio só guarda a caixa
  # quando vende, e é ela que vale para o anúncio que a Meta não mostra mais (sem fonte).
  def caixa_do_direct
    id = @fonte ? @fonte.redes.dig('instagram', :inbox_id) : cuidado&.inbox_id
    id && Inbox.find_by(id: id, account_id: @account.id)
  end

  private

  # O anúncio cujo criativo trocou de post (ou de redes): o cuidado passa a ter os de agora, lidos na hora (Anuncio), para
  # o motor achar o comentário que chega só com o id do post novo. É registro do que a Meta diz, não escolha de quem
  # abre a tela: por isso vale também para quem só vê. Grava só essas colunas (o que o dono escreveu não muda, e um
  # cuidado antigo que não passasse numa validação nova não pode derrubar a tela), e só se a linha ainda tem o que foi
  # lido (compare-and-set): um `salvar!` ao mesmo tempo não é atropelado. Sem mudança, nada é gravado.
  def acompanhar_o_criativo!
    return unless target_kind == 'ad' && cuidado && @networks.any?
    return if cuidado.post_ids == @post_ids && cuidado.network == rede_do_cuidado

    Crm::MetaAdsCommentCare.where(id: cuidado.id, network: cuidado.network)
                           .where('post_ids = ?::jsonb', cuidado.post_ids.to_json)
                           .update_all(post_ids: @post_ids, network: rede_do_cuidado, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    cuidado.reload
  end

  # Duas abas ligando o mesmo post ao mesmo tempo: a segunda esbarra no cuidado que a primeira acabou de criar (na
  # validação de unicidade ou, na corrida, no índice único). Relê o cuidado e aplica por cima, uma vez.
  def gravar!(atributos, user, de_novo: false)
    registro = cuidado || novo_cuidado(user)
    registro.assign_attributes(atributos)
    religar!(registro)
    # #2520: gravado, o cuidado de Facebook assina o `feed` da Página (o Facebook só manda o comentário com ele).
    Crm::MetaAds::ComentariosIa::AssinarFeedJob.para!(registro.tap(&:save!))
    @cuidado = registro
  rescue ActiveRecord::RecordNotUnique
    raise if de_novo

    reler_e_gravar!(atributos, user)
  rescue ActiveRecord::RecordInvalid => e
    return reler_e_gravar!(atributos, user) if !de_novo && e.record.new_record? && e.record.errors.of_kind?(:target_id, :taken)

    raise Error, "invalid_#{e.record.errors.attribute_names.first}"
  end

  # Voltar a cuidar recomeça a contar daqui: o que chegou com o cuidado pausado passa a ser "antes de ligar" (`waiting`)
  # e o "Ler e mandar" volta, para a IA cuidar dele. Sem isso, ele sumiria do painel ao religar.
  def religar!(registro)
    return unless registro.persisted? && registro.status_changed?(from: 'paused', to: 'on')

    registro.assign_attributes(started_at: Time.current, read_old_at: nil)
  end

  def reler_e_gravar!(atributos, user)
    remove_instance_variable(:@cuidado) if defined?(@cuidado)
    gravar!(atributos, user, de_novo: true)
  end

  def novo_cuidado(user)
    Crm::MetaAdsCommentCare.new(account: @account, target_kind: target_kind, target_id: target_id, started_at: Time.current,
                                created_by: user)
  end

  def cuidado_payload(to_see = [])
    escrito = cuidado || Crm::MetaAdsCommentCare.new(account: @account)
    {
      # O privado sai em alguma rede do alvo: no Facebook, só na Página com a `pages_messaging` concedida
      # (Rede.privado_liberado?, #2307).
      private_available: @networks.any? { |rede| Crm::MetaAds::ComentariosIa::Rede.privado_na_fonte?(@account, rede, @fonte) },
      network: rede_do_cuidado, care: cuidado ? escrito.status : 'off',
      message: escrito.message.to_s, para_quem: escrito.para_quem.to_s, phrases: Array(escrito.phrases),
      results: resultados.merge(skipped: 0),
      # #2487: o id do cuidado gravado (nil antes de ligar), para anexar o material só deste post ou anúncio.
      care_id: cuidado&.id, queue: na_fila(to_see)
    }.merge(leitura_dos_antigos(escrito.read_old_at)).merge(Crm::MetaAds::ComentariosIa::Escrita.no_painel(@account, escrito))
      .merge(escolhas(escrito))
  end

  def leitura_dos_antigos(desde)
    { read_old: desde.present?, read_old_at: desde&.iso8601 }
  end

  def ler_os_comentarios
    @fonte.ler(Crm::MetaAds::ComentariosIa::LeituraEmPaginas.new)
  end

  # Quem não está na lista: `comment_not_found` só quando a lista veio inteira.
  def nao_achou(lido)
    lido[:incompleta] == Crm::MetaAds::ComentariosIa::LeituraEmPaginas::FALHOU ? 'meta_unavailable' : 'comment_not_found'
  end

  # O comentário de primeiro nível que espera o dono, lido agora na Meta. A leitura que falha (Meta fora do ar, sem permissão)
  # vira o código dela; o comentário que não está mais na lista (privado mandado, respondido, apagado) é `comment_not_found`.
  def linha_do_dono(comment_id)
    lido = ler_os_comentarios
    raise Error, lido[:status] unless lido[:status] == 'ready'

    lido[:linhas].find { |linha| linha[:id].to_s == comment_id } || raise(Error, nao_achou(lido))
  end

  # O que a tela mostrou pode estar velho: o motivo de o comentário estar com o dono vale como agora.
  def conferir_o_privado!(linha)
    acoes = acoes_da_ia([linha[:id]])[linha[:id].to_s]
    @tratados = Crm::MetaAdsCommentAction.tratados_pela_pessoa(@account.id, [linha[:id]])
    recusa = privado_do_dono.recusa(linha, motivo(linha, acoes))
    raise Error, recusa if recusa
  end

  # Dois toques no mesmo comentário não põem dois envios na fila (TravaDoPrivado): o segundo recebe `in_progress`, e a tela
  # o trata como pedido já na fila, não como recusa.
  def travar_o_privado!(linha)
    raise Error, 'in_progress' unless Crm::MetaAds::ComentariosIa::TravaDoPrivado.tomar?(@account.id, linha[:network], linha[:id])

    @travou = true
  end

  def destravar_o_privado(linha)
    return unless @travou

    Crm::MetaAds::ComentariosIa::TravaDoPrivado.soltar(@account.id, linha[:network], linha[:id])
    @travou = false
  end

  # marca: o que a lista diz de cada comentário que o botão alcança.
  def mandar_a_todos!(marca, primeira: false)
    lido = ler_os_comentarios
    raise Error, lido[:status] unless lido[:status] == 'ready'

    ids = lista(lido)[:to_see].select { |item| item[marca] }.pluck(:id)
    linhas = lido[:linhas].select { |linha| ids.include?(linha[:id].to_s) }.sort_by { |linha| linha[:momento] }
    raise Error, nao_achou(lido) if linhas.empty?

    Crm::MetaAds::ComentariosIa::EsperaDoLimite.entrar_todos!(linhas.map { |linha| comentario_na_fila(linha) },
                                                              care: cuidado, decisao: 'private', de_novo: true, para_todos: true,
                                                              primeira: primeira)
    linhas.size
  end

  # Como o "Ler e mandar" põe o comentário na fila do motor: só ids e valores simples.
  def comentario_do_job(linha)
    comentario_na_fila(linha).para_o_job.stringify_keys
  end

  def comentario_na_fila(linha)
    Crm::MetaAds::ComentariosIa::Comentario.new(
      network: linha[:network], account_id: @account.id, inbox_id: linha[:inbox_id], post_id: linha[:post_id],
      ad_id: target_kind == 'ad' ? @alvo['ad_id'] : nil, comment_id: linha[:id].to_s, created_time: linha[:momento]
    )
  end

  # Quem responde e como o privado chega (#3306).
  def escolhas(care)
    Crm::MetaAds::ComentariosIa::Respondentes.new(care: care, fonte: @fonte).no_painel.merge(entrega(care).no_painel)
  end

  def lista(lido)
    acoes = acoes_da_ia((lido[:linhas] + lido[:escondidas]).pluck(:id))
    to_see = com_o_dono(lido[:linhas], acoes)
    contagens(Crm::MetaAds::ComentariosIa::Fonte.que_esperam(@account, lido))
      .merge(status: 'ready', to_see: to_see, hidden: escondidas_pela_ia(lido[:escondidas], acoes), results: resultados_da_lista(to_see))
  end

  def com_o_dono(linhas, acoes)
    carregar(linhas)
    quem_espera = Crm::MetaAds::ComentariosIa::QuemEspera.new(cuidado)
    por_pessoa(linhas, acoes).marcar(linhas.filter_map { |linha| item(linha, acoes[linha[:id].to_s]) })
                             .map { |item| item.merge(waiting: quem_espera.espera?(item[:kind])) }
  end

  # O que cada linha da lista pergunta, lido uma vez para todas.
  def carregar(linhas)
    ids = linhas.pluck(:id)
    @tratados = Crm::MetaAdsCommentAction.tratados_pela_pessoa(@account.id, ids)
    @proximas = Autonomia::Agents::QuemFala.comentarios_de_proximas(@account, linhas)
    privado_do_dono.carregar(ids)
  end

  # #4039: quem pediu o material aparece uma vez, por mais que tenha comentado. A espera que passou dos 7 dias não vai mais receber: não
  # esconde o pedido novo da mesma pessoa.
  def por_pessoa(linhas, acoes)
    na_fila = linhas.select { |linha| recente?(linha) }.pluck(:id).map(&:to_s)
                    .select { |id| acoes[id].key?(Crm::MetaAds::ComentariosIa::Registro::NA_FILA) }
    Crm::MetaAds::ComentariosIa::PessoasDoMaterial.new(@account.id, linhas, na_fila: na_fila, so_no_cartao: so_no_cartao)
  end

  # Fora do envio para todos: quem a IA não ia atender, quem não cabe no "para quem", quem já teve a segunda tentativa e quem é próximo do
  # dono (#4009). O "Tentar de novo" para todos também não alcança este último.
  def so_no_cartao
    (com_a_marca(REGISTRO::DESLIGADO_NA_FILA) - @receberiam) | @fora_do_criterio | com_a_marca(MARCA::DE_NOVO) | @proximas
  end

  def resultados_da_lista(to_see)
    resultados.merge(skipped: to_see.count { |linha| linha[:kind] == 'skipped' })
  end

  # unanswered: o que o "Ler e mandar" pode cuidar (até 7 dias e de antes de ligar); older: mais de 7 dias. Com a flag
  # da conversa, contam também as respostas de cliente (#2454, Fonte.que_esperam), que o LerAntigosJob põe na fila.
  def contagens(linhas)
    { unanswered: linhas.count { |linha| recente?(linha) && antes_de_ligar?(linha) }, older: linhas.count { |linha| !recente?(linha) } }
  end

  def escondidas_pela_ia(escondidas, acoes)
    escondidas.select { |linha| acoes[linha[:id].to_s].key?('hide') }.map { |linha| comentario(linha) }
  end

  def item(linha, acoes)
    acoes ||= {}
    kind = motivo(linha, acoes)
    return if kind.nil? || @no_direct.atendido?(linha[:id])

    pode = privado_do_dono.pode?(linha, kind)
    tentou = privado_do_dono.tentou_em(linha)
    conversa = acoes.values.compact.first
    caminho = caminho(conversa)
    comentario(linha).merge(kind: kind, conversation_path: caminho, can_send_private: pode,
                            can_turn_on_private: falta_ligar_o_privado?(linha, kind), close_person: @proximas.include?(linha[:id].to_s),
                            can_retry: pode && kind == 'failed' && pode_tentar_de_novo?(linha, tentou), owner_tried_at: tentou&.iso8601,
                            direct_open: aberto_no_direct?(linha, conversa, caminho),
                            read: acoes.key?(Crm::MetaAds::ComentariosIa::Registro::LIDO))
  end

  # Com o Direct aberto, "Responder" é lá: só para quem escreve na conversa (show?). Quem só lê (conversation_view) responde no comentário.
  def aberto_no_direct?(linha, conversation, caminho)
    caminho.present? && @no_direct.aberto?(linha[:id]) && escreve?(conversation)
  end

  def escreve?(conversation)
    @quem_abre ||= { user: @viewer, account: @account, account_user: AccountUser.find_by(account_id: @account.id, user_id: @viewer.id) }
    Pundit.policy!(@quem_abre, conversation).show?
  end

  def falta_ligar_o_privado?(linha, kind)
    %w[material queue_off].include?(kind) && !cuidado&.no_privado? && privado_do_dono.so_falta_o_cuidado?(linha, kind)
  end

  # Uma segunda tentativa para cada um. Para quem pediu o material (#4039), a primeira já foi um pedido do dono: ele pode tentar mais uma
  # vez por todos. O mesmo para quem o agente não chegou a mandar nada (MarcaDoPedido). Depois, só pelo botão de cada cartão.
  def pode_tentar_de_novo?(linha, tentou)
    id = linha[:id].to_s
    return false if @proximas.include?(id)
    return true if tentou.nil?

    (@pediram_o_material.include?(id) || com_a_marca(MARCA::PRIMEIRA).include?(id)) && com_a_marca(MARCA::DE_NOVO).exclude?(id)
  end

  # Por que o comentário está com o dono (`kind`), ou nil quando ele não está.
  def motivo(linha, acoes)
    return motivo_na_fila(linha) if acoes.key?(Crm::MetaAds::ComentariosIa::Registro::NA_FILA)

    kind = acoes.keys.filter_map { |acao| MOTIVO_DA_ACAO[acao] }.first || tipo_sem_acao(linha, acoes)
    kind && do_dono(kind, linha)
  end

  # O recado pessoal (#4009) vale antes do material: o privado não sai para ele (PrivadoDoDono), nem quando a pessoa tinha pedido antes.
  def do_dono(kind, linha)
    return Crm::MetaAds::ComentariosIa::PrivadoDoDono::PESSOA_PROXIMA if privado_do_dono.recado_pessoal?(linha, kind)
    return do_material(linha) if kind == 'no_private' && esperava_o_material?(linha)

    explicado(kind, linha)
  end

  # #4010: quem espera a vez não está com o dono, mesmo com o cuidado pausado (a fila continua quando ele volta), a não ser que os 7
  # dias tenham passado.
  def motivo_na_fila(linha)
    'expired' unless recente?(linha)
  end

  # `missed`: dos que o dono pediu para tentar de novo, quantos continuam com ele. Quem saiu da fila porque o privado foi desligado, ou
  # porque é próximo do dono, não conta (#4039): a rede não recusou ninguém.
  def na_fila(to_see)
    espera = Crm::MetaAds::ComentariosIa::EsperaDoLimite
    fila = cuidado ? espera.do_cuidado(cuidado, @fonte.redes.values.pluck(:inbox_id).uniq) : espera::NINGUEM
    sem_recusa = com_a_marca(REGISTRO::DESLIGADO_NA_FILA) | com_a_marca(REGISTRO::PROXIMA_NA_FILA)
    fila.except(:asked).merge(missed: (fila[:asked] & to_see.pluck(:id)).count { |id| sem_recusa.exclude?(id) })
  end

  def privado_do_dono
    @privado_do_dono ||= Crm::MetaAds::ComentariosIa::PrivadoDoDono.new(account: @account, cuidado: cuidado, fonte: @fonte,
                                                                        so_guardado: @so_guardado == true)
  end

  # O motivo que a tela explica melhor com o que se sabe do cuidado e da recusa da Meta.
  def explicado(kind, linha)
    return FICOU_COM_O_DONO if kind == 'no_private' && cuidado&.no_comentario?

    kind == 'failed' && @sem_permissao.include?(linha[:id].to_s) ? SEM_PERMISSAO : kind
  end

  def esperava_o_material?(linha)
    @pediram_o_material.include?(linha[:id].to_s) || saiu_da_fila?(linha)
  end

  # #4039: esperava a vez no limite por hora quando o dono desligou o privado.
  def saiu_da_fila?(linha)
    com_a_marca(REGISTRO::DESLIGADO_NA_FILA).include?(linha[:id].to_s)
  end

  def do_material(linha)
    return saiu_da_fila?(linha) ? 'expired' : 'material_older' unless recente?(linha)
    return 'material' if cuidado.nil?
    return 'queue_off' if saiu_da_fila?(linha) && cuidado.status == 'on'

    cuidado.no_privado? ? ja_no_privado(linha) : 'material'
  end

  # Com o privado ligado, falta voltar a cuidar ou só mandar.
  def ja_no_privado(linha)
    cuidado.status == 'paused' && privado_do_dono.so_falta_o_cuidado?(linha, 'material_pending') ? 'material_paused' : 'material_pending'
  end

  # nil: chegou depois de ligar, com o cuidado ligado, e a IA ainda não leu (está na fila dela): não fica com o dono.
  # Com o cuidado pausado, a IA não lê: fica com o dono (`paused`). Passado ESPERA_DA_IA sem nenhuma ação dela, o
  # comentário vem para o dono (`not_caught`, #2519): o evento pode não ter chegado, e nada pode sumir em silêncio.
  def tipo_sem_acao(linha, acoes)
    return 'older' unless recente?(linha)
    return 'skipped' if acoes.key?(Crm::MetaAds::ComentariosIa::Registro::LIDO)
    return 'waiting' if antes_de_ligar?(linha)
    return 'paused' if cuidado.status == 'paused'

    'not_caught' if linha[:momento] <= ESPERA_DA_IA.ago && @tratados.exclude?(linha[:id].to_s)
  end

  # Sem cuidado, tudo é de antes de ligar.
  def antes_de_ligar?(linha)
    cuidado.nil? || linha[:momento].nil? || linha[:momento] < cuidado.started_at
  end

  # `created_time`: há quanto tempo a pessoa espera (#2519), a tela mostra "há 3 horas".
  def comentario(linha)
    { id: linha[:id].to_s, network: linha[:network], author: linha[:author], text: linha[:text], created_time: linha[:momento]&.iso8601 }
  end

  # { comment_id => { ação => conversa } }, só as da IA nesta conta. De passagem, os recusados por permissão (#2307) e
  # quem pediu o material ou saiu da fila porque o privado foi desligado (#4039).
  def acoes_da_ia(ids)
    @sem_permissao = Crm::MetaAds::ComentariosIa::Registro.sem_permissao(@account.id, ids)
    @pediram_o_material = Set.new
    @marcas = {}
    @receberiam = Set.new
    @fora_do_criterio = Set.new
    acoes = Crm::MetaAdsCommentAction.where(account_id: @account.id, actor: Crm::MetaAds::ComentariosIa::Registro::ACTOR,
                                            comment_id: ids.map(&:to_s)).includes(conversation: :inbox).to_a
    @no_direct = Crm::MetaAds::ComentariosIa::NoDirect.new(acoes)
    acoes.each_with_object(Hash.new { |hash, key| hash[key] = {} }) do |acao, por_comentario|
      por_comentario[acao.comment_id][acao.action] = acao.conversation
      separar_a_marca(acao)
    end
  end

  def separar_a_marca(acao)
    @pediram_o_material << acao.comment_id if Crm::MetaAds::ComentariosIa::Cuidar::MATERIAL.include?(acao.ai_decision)
    @fora_do_criterio << acao.comment_id if acao.ai_decision == Crm::MetaAds::ComentariosIa::AceiteDoConvite::FORA_DO_CRITERIO
    @receberiam << acao.comment_id if receberia?(acao)
    (@marcas[acao.ai_reason] ||= Set.new) << acao.comment_id if MARCAS.include?(acao.ai_reason)
  end

  # Os comentários com uma marca nossa em `ai_reason`. Sem a lista lida, nenhum.
  def com_a_marca(marca)
    @marcas.to_h.fetch(marca, Set.new)
  end

  # Sem certeza suficiente, a IA deixou com o dono: a escolha dela fica gravada, mas não vale como decisão.
  def receberia?(acao)
    RECEBEM_O_PRIVADO.include?(acao.ai_decision) && acao.ai_confidence.to_f >= Crm::MetaAds::ComentariosIa::Classificador::CERTEZA_MINIMA
  end

  def resultados
    return SEM_RESULTADO unless cuidado

    self.class.resultados(@account, [cuidado], @viewer).fetch(cuidado.id)
        .merge(entrega(cuidado).resultados(self.class.enviadas_vistas(@account, [cuidado.id.to_s], @viewer)))
  end

  def entrega(care)
    Crm::MetaAds::ComentariosIa::EntregaNoPainel.new(care: care, networks: @networks)
  end

  def caminho(conversation)
    return if conversation.nil? || !@conversation_access.call(conversation)

    "/app/accounts/#{conversation.account_id}/conversations/#{conversation.display_id}"
  end

  def recente?(linha)
    linha[:momento].present? && linha[:momento] >= Crm::MetaAds::ComentariosIa::Cuidar::JANELA.ago
  end

  def rede_do_cuidado
    @networks.size > 1 ? 'both' : @networks.first
  end

  def target_kind
    @alvo['kind']
  end

  def target_id
    self.class.target_id_do(@alvo)
  end
end
