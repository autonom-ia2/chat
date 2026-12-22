# IA cuida dos comentários (#2212): o que acontece com um comentário novo num post ou anúncio de que a IA cuida.
#
# 1. Filtra o que não é dela: flag desligada, caixa de outra conta ou de outro canal, resposta a outro comentário, post
#    sem cuidado ou pausado, ou comentário com mais de 7 dias (o privado não sai mais). O de cliente sem cuidado ligado
#    fica registrado (`no_care`, #2519): o Esperando o conta, e nada some em silêncio.
#    Com a flag meta_ads_comentarios_ia (#2454), a resposta dentro de um comentário entra: a de cliente é
#    decidida como um comentário próprio, com o de cima (lido na Meta pelo id, Rede#ler_pai) à parte, como contexto. A
#    da própria conta (o perfil ou a Página, inclusive a frase pública que a IA posta) nunca entra. O privado para
#    resposta vai à Meta, que decide (o teste real é do próprio produto, na conta piloto). A recusa dela com código é
#    final: a pessoa recebe só a frase pública que não promete o privado (o preço, se o dono ligou essa chave); sem ela,
#    o comentário fica com o dono. A recusa, com o código e o subcódigo, fica gravada pela Rede.
# 2. Reivindica o comentário (Registro, `ai_seen`) ANTES da IA: o webhook reenviado, ou outro job do mesmo comentário,
#    sai aqui sem gastar nada. Não há teto de uso (decisão do Rodrigo, #2454): as guardas são contra defeito, não
#    contra uso — o mesmo comentário não é decidido duas vezes (esta reserva) e um privado por pessoa em cada post
#    (a reserva da pessoa, no passo 4).
# 3. Lê o comentário na Meta (o evento leva só ids, #2327). Se a Meta diz que não dá (apagado, sem permissão), ele fica
#    descartado; se ela não responde, o job tenta de novo (CuidarJob, com teto).
#    Depois, pergunta à IA o que fazer (Classificador), com a legenda do post. IA fora do ar, ou a legenda sem resposta
#    da Meta: o job tenta de novo. Sem a legenda, "quanto custa esse?" pode ser decidido errado, e o motor não manda
#    privado no escuro; esgotadas as tentativas, o comentário fica com o dono. O que a IA escolheu, a certeza e o motivo
#    ficam na linha `ai_seen` (#2424), também quando ela age.
#    Quem comentou é próximo do dono (#4009, QuemFala)? Antes, uma pergunta à parte: conversa pessoal ou da empresa
#    (AssuntoPessoal). Só o da empresa segue, como o de qualquer cliente. O pessoal (`kept_for_owner`), a dúvida e a falha da
#    IA (`ai_unread`) ficam com o dono, sem resposta. A resposta fica gravada (Registro#assunto!): o job repetido não pergunta
#    de novo nem muda de ideia. Editado nesse meio-tempo, o comentário também fica com o dono. E o da empresa que o
#    Classificador deixaria sem resposta fica com o dono (`kept_for_owner`): o de quem é próximo nunca some.
#    A IA que não cuidou (sem certeza, IA barrada pela flag ou sem chave) grava `ai_unread`: o comentário
#    fica com o dono, no "Esperando você", nunca some.
# 4. Faz:
#    - privado ou preço: reserva a pessoa no post (um privado por pessoa, antes da Meta), manda o privado e põe o
#      comentário no topo da conversa. Depois responde no comentário com a frase da vez, ou com o preço, se a pessoa
#      ligou essa chave. Privado recusado: a reserva da pessoa sai, nada em público, e a conversa fica para a pessoa.
#      Sem resposta da Meta (pode ter saído): a reserva fica, e a conversa vai para a pessoa conferir no direct;
#    - pergunta, com a resposta no comentário ligada (#3306): o agente escreve e a IA responde ali mesmo, à vista de todos,
#      quantas vezes a pessoa perguntar. Se o dono pausou ou alguém da equipe agiu enquanto ela escrevia, nada sai. O
#      que ele não sabe fica com o dono, e nunca sai frase fixa;
#    - pediu o material do post, e o cuidado só responde no comentário (#4039): fica com o dono, sem resposta e sem conversa urgente. O
#      Painel diz "Pediu o material" e leva a ligar o privado. Pedido numa resposta, que o Painel não lista, abre conversa sem urgência;
#    - aceitou o convite do post, mas não cabe no "para quem" do dono (AceiteDoConvite): o mesmo, e quem manda é ele;
#    - reclamação: não responde, e a conversa abre urgente para a pessoa;
#    - propaganda: esconde;
#    - o resto: nada (a reivindicação já registra que a IA leu).
#    - #2458: a frase do comentário e a do privado são escritas pela IA
#      para este comentário (Escrita), as duas ANTES de qualquer envio. O que o agente não sabe, e o comentário sobre o
#      assunto proibido do dono (`owner_topic`), ficam com o dono (`kept_for_owner`). O preço que o dono escreveu vale
#      no lugar da frase escrita. Sem agente que possa escrever, as frases fixas (o motivo vai ao log).
#    Sem oferta na ficha nem "para quem" do dono, ou na rede em que o privado não está liberado (a Página sem a
#    `pages_messaging` concedida, #2307),
#    nunca manda privado: a pergunta fica com o dono (`kept_for_owner`, "Esperando você" no Painel).
#
# Erro antes de a IA agir na Meta solta a reivindicação e sobe: o job tenta de novo. Depois de agir, a reivindicação
# fica, para o reenvio não mandar o privado de novo. No privado, "agir" é a chamada à Meta (`attempted_at`, em `mandar`).
class Crm::MetaAds::ComentariosIa::Cuidar # rubocop:disable Metrics/ClassLength -- no teto antes do #2458; a escrita fica entre a reserva e o envio
  FLAG = 'meta_ads_comentarios_ia'.freeze
  # Até quando o comentário aceita o Private Reply.
  JANELA = 7.days
  # Era o caso do privado, mas ele não sai aqui (sem o que mandar, ou a rede ainda não o libera).
  FICA_COM_O_DONO = 'kept_for_owner'.freeze
  # As decisões que deixam o comentário com o dono, sem resposta e sem conversa: o que não pôde sair no privado, o assunto dele
  # (#2458) e o material pedido (#4039): no cuidado que só responde no comentário, ou por quem não cabe no "para quem". A decisão da IA fica
  # na linha `ai_seen`.
  MATERIAL = [Crm::MetaAds::ComentariosIa::Classificador::PEDIU_O_MATERIAL,
              Crm::MetaAds::ComentariosIa::AceiteDoConvite::FORA_DO_CRITERIO].freeze
  COM_O_DONO = [FICA_COM_O_DONO, Crm::MetaAds::ComentariosIa::Classificador::DONO, *MATERIAL].freeze
  # A decisão do Classificador que não deixa nada para ninguém.
  NAO_RESPONDE = 'no_reply'.freeze

  # #2519: o comentário como fica nas linhas do Registro, que o Esperando conta por anúncio. Também o CuidarJob, quando
  # as tentativas acabam.
  # - No Facebook o evento vem sem `ad_id`; com o cuidado de um anúncio, a linha leva o anúncio dele.
  # - A resposta dentro de um comentário (#2454) vai sem anúncio: a lista "Esperando você" mostra só o primeiro nível,
  #   e o número conta o mesmo que a lista.
  # A Conversa e a Rede seguem com o comentário como chegou (a chave da conversa usa o `ad_id` do evento). As linhas que
  # a Rede grava (a resposta pública, o esconder, o privado do Facebook) ficam com o `ad_id` do evento: nenhuma delas fica
  # com o dono, e o número não as conta.
  def self.registrado(comentario, care = cuidado_de(comentario))
    return comentario.class.new(**comentario.to_h, ad_id: nil) if comentario.resposta?
    return comentario if comentario.ad_id.present? || care&.target_kind != 'ad'

    comentario.class.new(**comentario.to_h, ad_id: care.target_id)
  end

  def self.cuidado_de(comentario)
    Crm::MetaAdsCommentCare.cuidando(account_id: comentario.account_id, network: comentario.network, post_id: comentario.post_id,
                                     ad_id: comentario.ad_id)
  end

  def initialize(comentario, rede: nil, classificador: nil, conversa: Crm::MetaAds::ComentariosIa::Conversa,
                 registro: Crm::MetaAds::ComentariosIa::Registro)
    @comentario = comentario
    @rede = rede
    @classificador = classificador
    @conversa = conversa
    @registro = registro
  end

  # ultima_tentativa: o job não volta depois desta.
  def call(ultima_tentativa: false)
    @ultima_tentativa = ultima_tentativa
    return @registro.sem_cuidado!(registrado) if sem_cuidado?

    cuidar if cuidar? && @registro.reservar!(registrado)
  end

  private

  # Depois da reserva: um erro antes de agir na Meta solta a leitura, para o job tentar de novo. Depois de agir, não.
  # O comentário que a Meta diz que não dá para ler (apagado, sem permissão) fica com a reserva: descartado, não volta.
  def cuidar
    lido = rede.ler
    return descartar if lido.nil?

    @comentario = @comentario.lido(**lido)
    return da_conta_na_leitura if da_conta?

    decisao = decidir
    decisao ? executar(decisao) : sem_certeza
  rescue Crm::MetaAds::ComentariosIa::Classificador::Bloqueado => e
    nao_cuidou(e.code)
  rescue StandardError
    soltar_leitura unless @agiu
    raise
  end

  # O privado só sai com o que mandar (oferta ou "para quem") e na rede que já o libera; senão, a pergunta fica com o
  # dono (FICA_COM_O_DONO: o Painel a mostra em "Esperando você", não como "não se aplica").
  def decidir
    return decisao_da_conversa_pessoal if conversa_pessoal?

    avaliacao = avaliar
    @pedido = avaliacao&.pedido
    @registro.decisao!(registrado, avaliacao) if avaliacao
    decisao = avaliacao&.chave
    return sem_sumir(decisao) unless %w[private price].include?(decisao)

    care.privado? && rede.privado_disponivel? ? decisao : FICA_COM_O_DONO
  end

  # #4009: a pergunta à parte já disse que o comentário da pessoa próxima é da empresa. Se o Classificador não responderia, ele
  # fica com o dono em vez de sumir. A escolha do Classificador continua na linha `ai_seen`.
  def sem_sumir(decisao)
    decisao == NAO_RESPONDE && quem_comentou.proxima? ? FICA_COM_O_DONO : decisao
  end

  # #4009: com quem é próximo do dono, só segue o comentário que é da empresa, com certeza.
  def conversa_pessoal?
    quem_comentou.proxima? && !Crm::MetaAds::ComentariosIa::AssuntoPessoal.da_empresa?(assunto_da_pessoa_proxima)
  end

  # Na dúvida, ou sem a resposta da IA, nil: também fica com o dono (`ai_unread`), sem nova tentativa.
  def decisao_da_conversa_pessoal
    certeza = assunto_da_pessoa_proxima.to_h.fetch('certeza', 0)
    FICA_COM_O_DONO if certeza >= Crm::MetaAds::ComentariosIa::AssuntoPessoal::CERTEZA_MINIMA
  end

  # Perguntado uma vez por comentário, também entre as tentativas do job (Registro#assunto!). A legenda e o comentário de cima vêm
  # antes: sem resposta da Meta, o job tenta de novo e nada foi perguntado.
  def assunto_da_pessoa_proxima
    return @assunto_da_pessoa_proxima if defined?(@assunto_da_pessoa_proxima)

    @assunto_da_pessoa_proxima = @registro.assunto(registrado, @comentario.text) || perguntar_o_assunto
  end

  def perguntar_o_assunto
    pai = rede.ler_pai if @comentario.resposta?
    assunto = Crm::MetaAds::ComentariosIa::AssuntoPessoal.new(care: care, comentario: @comentario.text, legenda: rede.legenda, pai: pai).avaliar
    assunto && @registro.assunto!(registrado, @comentario.text, assunto)
  end

  # Na resposta, o comentário de cima vai à IA à parte (Classificador, `parent_comment`).
  def avaliar
    return classificador.avaliar!(@comentario.text) unless @comentario.resposta?

    classificador.avaliar!(@comentario.text, pai: rede.ler_pai)
  rescue Crm::MetaAds::ComentariosIa::AceiteDoConvite::SemResposta => e
    raise unless @ultima_tentativa

    e.avaliacao
  end

  # O autor só veio na leitura (comentário da lista) e é a própria conta: a leitura sai, e nada fica gravado.
  def da_conta_na_leitura
    Rails.logger.info("[comentarios_ia] comentário da própria conta ignorado #{ids}")
    soltar_leitura
  end

  # Uma falha ao soltar não pode trocar o erro original: é ele que diz ao job se tenta de novo.
  def soltar_leitura
    @registro.soltar!(registrado, Crm::MetaAds::ComentariosIa::Registro::LIDO)
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: Account.find_by(id: @comentario.account_id)).capture_exception
  end

  # O comentário fica com o dono, com o porquê só no log (ids, nunca o texto).
  def nao_cuidou(motivo, conversation: nil)
    Rails.logger.info("[comentarios_ia] não cuidou motivo=#{motivo} #{ids}")
    @registro.gravar!(registrado, Crm::MetaAds::ComentariosIa::Registro::NAO_CUIDOU, **{ conversation: conversation }.compact)
  end

  # A dúvida se uma resposta pediu o material também abre a conversa (`fica_com_o_dono`).
  def sem_certeza
    return nao_cuidou('sem_certeza') unless pedido_numa_resposta?

    agir { nao_cuidou('sem_certeza', conversation: conversa_do_pedido) }
  end

  def ids
    "account=#{@comentario.account_id} network=#{@comentario.network} comment=#{@comentario.comment_id}"
  end

  def descartar
    Rails.logger.info("[comentarios_ia] comentário não lido, descartado: account=#{@comentario.account_id} " \
                      "network=#{@comentario.network} comment=#{@comentario.comment_id}")
  end

  def cuidar?
    return false if inbox.nil? || !do_motor? || care.nil? || rede.nil?
    return false unless inbox.account.feature_enabled?(FLAG)

    na_janela? && !pessoa_agiu?
  end

  # #2519: passados 10 min o comentário aparece ao dono no "Esperando você", mas o job pode ainda tentar de novo (Meta ou
  # IA fora do ar). Se a pessoa já respondeu, escondeu ou apagou, a IA não age por cima dela. O privado que a pessoa
  # mandou segue o caminho de antes (a IA vê a reserva dela e diz "já recebeu").
  def pessoa_agiu?
    Crm::MetaAdsCommentAction.exists?(account_id: @comentario.account_id, network: @comentario.network,
                                      comment_id: @comentario.comment_id.to_s, actor: 'user', action: Crm::MetaAdsCommentAction::BY_USER)
  end

  # #2519: o comentário de cliente num anúncio (com o `ad_id`, que só o Instagram manda) sem cuidado ligado (nenhum, ou o
  # do anúncio pausado) fica registrado (`no_care`), para o Esperando contar o que está com o dono. Antes, sumia sem
  # rastro. Sem o anúncio, nenhuma leitura usaria a linha. Só o primeiro nível, como a lista "Esperando você".
  def sem_cuidado?
    return false if @comentario.ad_id.blank? || @comentario.resposta? || inbox.nil? || !do_motor? || care.present?

    inbox.account.feature_enabled?(FLAG) && na_janela?
  end

  # O comentário de primeiro nível e a resposta dentro dele (#2454), nunca o da própria conta.
  def do_motor?
    !da_conta?
  end

  # O perfil ou a Página da própria conta (o dono do evento ou o da caixa): a frase pública que a IA posta, ou a
  # resposta do dono, não volta para ela.
  def da_conta?
    autor = @comentario.from_id.to_s
    return false if autor.blank?

    [@comentario.owner_id, inbox.channel.try(:instagram_id), inbox.channel.try(:page_id)].compact.map(&:to_s).include?(autor)
  end

  def na_janela?
    @comentario.momento.present? && @comentario.momento >= JANELA.ago
  end

  # `@agiu` marca o ponto sem volta: daqui em diante algo já saiu (Meta chamada, conversa aberta), e um erro não solta a
  # leitura. Antes dele (reserva da pessoa, por exemplo), o erro solta, e o job tenta de novo.
  def executar(decisao)
    case decisao
    when 'private', 'price' then privado(decisao)
    when Crm::MetaAds::ComentariosIa::Classificador::NO_COMENTARIO then no_comentario(decisao)
    when 'to_you' then agir { para_voce('to_you') }
    when 'hide' then esconder
    when *COM_O_DONO then fica_com_o_dono
    end
  end

  # #4039: o material pedido numa resposta dentro de um comentário. O "Esperando você" só mostra o primeiro nível: sem a conversa, ninguém
  # saberia do pedido. Ela abre sem urgência, com o porquê. Sem quem comentou, não há com quem abrir.
  def fica_com_o_dono
    return @registro.gravar!(registrado, FICA_COM_O_DONO) unless pedido_numa_resposta?

    agir { @registro.gravar!(registrado, FICA_COM_O_DONO, conversation: conversa_do_pedido) }
  end

  def pedido_numa_resposta?
    @pedido.present? && @comentario.resposta? && @comentario.from_id.present?
  end

  def conversa_do_pedido
    @conversa.para_voce!(@comentario, care, @pedido)
  end

  def agir
    @agiu = true
    yield
  end

  # #3306: a resposta no próprio comentário. Nada sai antes de o agente escrever: a IA fora do ar solta a leitura, e o job
  # tenta de novo. Sem saber quem comentou, pode ser a própria conta (a Graph às vezes omite o autor da resposta dela): fica
  # com o dono, e a IA nunca responde a si mesma. A IA leva segundos: antes de publicar, confere de novo se a pessoa já agiu
  # no comentário e se o dono não pausou nem desligou a resposta.
  def no_comentario(decisao)
    return nao_cuidou('sem_quem_comentou') if @comentario.from_id.blank?

    textos = textos_escritos(decisao)
    return fica_com_o_dono if textos.key?(:dono)
    return if pessoa_agiu?
    return nao_cuidou('desligado_no_meio') unless ainda_responde?

    publicar(textos[:publico])
  end

  def ainda_responde?
    Crm::MetaAdsCommentCare.on.find_by(id: care.id)&.no_comentario? || false
  end

  def publicar(texto)
    return contar_resposta if agir { rede.responder(texto) }

    recusou('reply')
    @registro.gravar!(registrado, Crm::MetaAds::ComentariosIa::Registro::NAO_CUIDOU)
  end

  # O número da tela (Painel, `results.public`), somado no banco: dois comentários ao mesmo tempo contam os dois.
  def contar_resposta
    Crm::MetaAdsCommentCare.update_counters(care.id, public_answers_count: 1) # rubocop:disable Rails/SkipsModelValidations
  end

  # Sem saber quem comentou, não dá para garantir um privado por pessoa: fica com o dono. A pessoa que já tem o privado
  # deste post (outro comentário dela) não recebe outro.
  def privado(decisao)
    return nao_cuidou('sem_quem_comentou') if @comentario.from_id.blank? || @comentario.post_id.blank?

    return ja_tem_privado unless @registro.reservar_pessoa!(registrado)
    # Com gente esperando o limite por hora da Meta nesta caixa (#4010), quem chega entra na fila, e a IA só escreve na vez.
    return esperar(decisao) if gente_na_frente?

    textos = textos_reservados(decisao)
    # O agente não soube escrever: fica com o dono, no "Esperando você".
    return fica_com_o_dono if textos.key?(:dono)

    inicio = Time.current
    envio = mandar(textos[:privado])
    return nao_saiu(envio, decisao) unless envio.ok

    na_conversa(envio.conversation, inicio)
    responder(decisao, textos[:publico])
  end

  # Um erro nosso (defeito, banco fora do ar) nunca prende a pessoa em silêncio. Antes de a Meta ser chamada, nada saiu: a
  # reserva da pessoa e a do comentário saem, e o job tenta de novo. Com a chamada feita, o privado pode ter saído: nada é
  # mandado outra vez, e a equipe recebe a conversa para conferir, como quando a Meta não responde.
  def mandar(texto)
    agir { rede.privado(care, texto: texto) }
  rescue StandardError => e
    unless @registro.chamou_a_meta?(registrado)
      desfazer_o_privado
      raise
    end
    ChatwootExceptionTracker.new(e, account: inbox.account).capture_exception
    Crm::MetaAds::ComentariosIa::Rede::Envio.new(ok: false, talvez_entregue: true)
  end

  def desfazer_o_privado
    @registro.soltar!(registrado, 'private_reply')
    @registro.soltar_pessoa!(registrado)
    @agiu = false
  end

  # #2458: com a escrita ligada, a mensagem do privado e a frase do comentário escritas pela IA (Escrita#textos), as duas
  # antes de qualquer envio e depois da reserva da pessoa: quem já tem o privado deste post não gasta IA. Nada saiu
  # (fica com o dono, ou a IA fora do ar): a reserva sai.
  def textos_reservados(decisao)
    return {} unless Crm::MetaAds::ComentariosIa::Escrita.ligada?(inbox.account)

    textos = textos_escritos(decisao)
    @registro.soltar_pessoa!(registrado) if textos.key?(:dono)
    textos
  rescue Crm::MetaAds::ComentariosIa::Classificador::Erro
    @registro.soltar_pessoa!(registrado)
    raise
  end

  def textos_escritos(decisao)
    Crm::MetaAds::ComentariosIa::Escrita.new(care: care, inbox: inbox, legenda: rede.legenda, foto: texto_da_foto, quem: quem_comentou)
                                        .textos(decisao, comentario: @comentario.text, pai: rede.ler_pai)
  end

  # A frase pública depois do privado (a escrita pela IA, ou a do dono). A Meta recusou: o dono vê "não cuidei" e
  # responde ele.
  def responder(decisao, escrita = nil)
    return if rede.responder(escrita || care.resposta_publica(decisao, @registro.vez(@comentario.account_id)))

    recusou('reply')
    @registro.gravar!(registrado, Crm::MetaAds::ComentariosIa::Registro::NAO_CUIDOU)
  end

  # Já feito (pela pessoa, na tela do #2196, ou por outro job): nada a mostrar. Sem resposta da Meta, pode ter saído: a
  # reserva da pessoa fica. Recusa: a reserva sai.
  def nao_saiu(envio, decisao)
    return outro_envio if envio.erro == Crm::MetaAds::ComentariosIa::Rede::JA_FEITO
    return para_voce('private_reply_unsure') if envio.talvez_entregue

    return limite_da_meta(envio, decisao) if Crm::MetaAds::ComentariosIa::LimiteDaMeta.do_envio?(envio)

    @registro.soltar_pessoa!(registrado)
    return recusado_em_resposta(envio, decisao) if @comentario.resposta? && envio.codigo.present?

    para_voce('private_reply_failed', recusa: { codigo: envio.codigo, subcodigo: envio.subcodigo })
  end

  # Limite de chamadas da Meta não é recusa (#2454, #4010): o comentário entra na fila da caixa (EsperaDoLimite) e sai na
  # vez dele. A leitura, a decisão e a reserva da pessoa ficam: nada é decidido de novo, nem pelo dono.
  def limite_da_meta(envio, decisao)
    Rails.logger.info("[comentarios_ia] limite da Meta no privado codigo=#{envio.codigo} http=#{envio.http} #{ids}")
    # A Meta recusou: nada saiu. Se a espera não puder ser gravada, a leitura sai, e o job tenta de novo.
    @agiu = false
    esperar(decisao, limite: true)
  end

  def gente_na_frente?
    Crm::MetaAds::ComentariosIa::EsperaDoLimite.gente_na_vez?(@comentario.inbox_id)
  end

  def esperar(decisao, limite: false)
    Crm::MetaAds::ComentariosIa::EsperaDoLimite.entrar!(@comentario, care: care, decisao: decisao, pedido: @pedido, limite: limite)
  end

  # #2454: a Meta recusou o privado na resposta (2º nível), com código. É final: não volta para a fila. A pessoa recebe
  # só a frase pública que não promete o privado (o preço, se o dono ligou essa chave); sem ela, fica com o dono. A
  # recusa, com o código e o subcódigo, já ficou gravada pela Rede; aqui o motivo vai ao log, só com ids e códigos.
  def recusado_em_resposta(envio, decisao)
    Rails.logger.info("[comentarios_ia] privado em resposta recusado codigo=#{envio.codigo} subcodigo=#{envio.subcodigo} #{ids}")
    frase = care.price_reply.presence if decisao == 'price'
    return fica_com_o_dono if frase.nil?
    return if rede.responder(frase)

    recusou('reply')
    @registro.gravar!(registrado, Crm::MetaAds::ComentariosIa::Registro::NAO_CUIDOU)
  end

  # O comentário no topo da conversa do privado, e o id dela na linha do privado. O privado já saiu: uma falha aqui vai
  # para o rastreador e não impede a resposta pública (a reserva da pessoa já marca o envio).
  def na_conversa(conversation, inicio)
    return Rails.logger.warn("[comentarios_ia] privado sem conversa gravada #{ids}") if conversation.nil?

    @conversa.anotar!(conversation, @comentario, care, nova: conversation.created_at >= inicio)
    @registro.vincular!(registrado, 'private_reply', conversation)
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: inbox.account).capture_exception
  end

  def recusou(acao)
    Rails.logger.warn("[comentarios_ia] a Meta recusou #{acao} #{ids}")
  end

  # A Meta não escondeu: a propaganda segue no post, e o dono vê "não cuidei".
  def esconder
    return if agir { rede.esconder }

    recusou('hide')
    @registro.gravar!(registrado, Crm::MetaAds::ComentariosIa::Registro::NAO_CUIDOU)
  end

  # Outro envio deste comentário (a pessoa na tela, ou outro job). Confirmado pela Meta: "já recebeu". Ainda saindo, ou
  # recusado depois: não dá para dizer que recebeu; a reserva da pessoa sai (quem enviar marca de novo) e fica com o
  # dono como "não cuidei".
  def outro_envio
    return ja_tem_privado if privado_confirmado?

    @registro.soltar_pessoa!(registrado)
    nao_cuidou('outro_envio_sem_confirmacao')
  end

  def privado_confirmado?
    Crm::MetaAdsCommentAction.where(account_id: @comentario.account_id, network: @comentario.network, comment_id: @comentario.comment_id.to_s,
                                    action: 'private_reply').where.not(confirmed_at: nil).exists?
  end

  # O Painel mostra "já recebeu o privado" em vez de "não se aplica".
  def ja_tem_privado
    @registro.gravar!(registrado, Crm::MetaAds::ComentariosIa::Registro::JA_TEM_PRIVADO)
  end

  # Uma vez só por comentário: o `ai_seen` já deixou um job só cuidando dele.
  # recusa: o código e o subcódigo da Meta no privado recusado (#2307); o Painel diz quando foi falta de permissão.
  def para_voce(motivo, recusa: {})
    codigos = recusa.compact
    opcoes = { conversation: @conversa.para_voce!(@comentario, care, motivo) }.merge(codigos.empty? ? {} : { recusa: codigos })
    @registro.gravar!(registrado, motivo, **opcoes)
  end

  def registrado
    self.class.registrado(@comentario, care)
  end

  def inbox
    return @inbox if defined?(@inbox)

    @inbox = Inbox.find_by(id: @comentario.inbox_id, account_id: @comentario.account_id)
  end

  def care
    @care ||= self.class.cuidado_de(@comentario)
  end

  def classificador
    @classificador ||= Crm::MetaAds::ComentariosIa::Classificador.new(care: care, legenda: rede.legenda, foto: texto_da_foto)
  end

  # Só chamado depois da leitura na Meta: no Facebook e no "Ler e mandar", o id de quem comentou vem dela.
  def quem_comentou
    @quem_comentou ||= Autonomia::Agents::QuemFala.no_comentario(@comentario, inbox)
  end

  # O que a foto do post mostra (#2454), lido do banco: a leitura é feita no passo 1 da tela, nunca aqui.
  def texto_da_foto
    Crm::MetaAds::ComentariosIa::Foto.texto_para_ia(inbox.account, @comentario.network, @comentario.post_id)
  end

  def rede
    @rede ||= Crm::MetaAds::ComentariosIa::Rede.para(inbox, @comentario)
  end
end
