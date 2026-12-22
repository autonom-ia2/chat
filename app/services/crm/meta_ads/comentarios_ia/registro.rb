# IA cuida dos comentários (#2212): o que a IA fez com cada comentário, na tabela de ações do #2196
# (crm_meta_ads_comment_actions, Crm::MetaAdsCommentAction), com actor 'ai'.
#
# Duas ações são únicas por comentário (índice único parcial do #2196) e servem de reivindicação, gravadas ANTES:
# - `ai_seen`, antes da IA: o webhook que a Meta reenvia, ou outro job do mesmo comentário, sai sem gastar nada. Com
#   ela, só um job cuida de cada comentário, e as outras ações saem uma vez só;
# - `private_reply`, antes da Meta, com os estados do #2196 (docs/meta/comentarios-instagram.md): reservado
#   (record!), `attempt!` logo antes da chamada, `confirm!` quando a Meta aceita. Recusa 4xx: a linha sai (soltar!).
#   Sem resposta ou 5xx: a linha fica sem confirmação e travada, porque a Meta pode ter entregado. A reserva que nunca
#   chegou à chamada vence em Crm::MetaAdsCommentAction::RESERVED_TTL e sai antes da próxima (soltar_abandonada!).
# As outras são registro do que já aconteceu, gravadas depois (gravar!).
#
# Ações da IA: ai_seen (a IA leu o comentário), private_reply, reply, hide, to_you (reclamação
# passada à pessoa), private_reply_failed (o privado que a Meta recusou), private_reply_unsure (a Meta não respondeu ao
# privado: pode ter saído), kept_for_owner (a pergunta que era o caso do privado, mas ele não sai ali; o material pedido no cuidado que
# só responde no comentário, que a linha ai_seen diz em ai_decision, #4039), ai_unread (a
# IA não cuidou: a Meta ou a IA fora do ar em todas as tentativas, sem certeza, sem saber quem comentou,
# ou a Meta não escondeu) e private_reply_already (era o caso do privado, mas a pessoa já tem um deste post). As seis
# últimas formam o "Esperando você". no_care (#2519): chegou sem cuidado ligado, e a IA não cuidou (Esperando).
# close_person_topic (#4009): quem comentou é próximo do dono, e a IA disse se o assunto era pessoal ou da empresa.
#
# O privado por pessoa em cada post (Crm::MetaAdsCommentPerson) é reservado aqui também, antes da Meta.
module Crm::MetaAds::ComentariosIa::Registro # rubocop:disable Metrics/ModuleLength -- um lugar só para as ações da IA no comentário
  ACTOR = 'ai'.freeze
  # A marca de envio automático (Autonomia::Agents::Operate::PessoaDaEquipe::MARCAS_DE_ENVIO_AUTOMATICO) na mensagem do
  # privado que a IA mandou, no Instagram e no Messenger: o id da linha `private_reply` dela.
  MARCA = 'meta_ads_comment_action_id'.freeze
  LIDO = 'ai_seen'.freeze
  NAO_CUIDOU = 'ai_unread'.freeze
  # Era o caso do privado, mas a pessoa já tem um deste post (outro comentário dela, ou o que alguém mandou na tela).
  JA_TEM_PRIVADO = 'private_reply_already'.freeze
  # O limite de mensagens por hora da Meta (#4010, EsperaDoLimite): a pessoa está na fila, ou os 7 dias passaram antes da
  # vez dela.
  NA_FILA = 'private_reply_waiting'.freeze
  VENCEU_NA_FILA = 'private_reply_expired'.freeze
  # #4039: a pessoa esperava a vez, e o dono desligou o privado. Vai em `ai_reason` de `kept_for_owner`: a ação continua sendo uma que as
  # versões anteriores conhecem.
  DESLIGADO_NA_FILA = 'private_turned_off_in_queue'.freeze
  # O mesmo, para quem estava no envio para todos e foi marcado como próximo do dono (#4009) antes da vez: ele decide por esta pessoa.
  PROXIMA_NA_FILA = 'close_person_in_queue'.freeze
  # Chegou sem cuidado ligado (#2519): a IA não cuida, e o comentário fica com o dono. Antes, sumia sem registro.
  SEM_CUIDADO = 'no_care'.freeze
  # #4009: a resposta do AssuntoPessoal. Não é desfecho: sobrevive à leitura que o job solta para tentar de novo.
  ASSUNTO = 'close_person_topic'.freeze
  # #3489: o envio que o dono pediu pelo botão terminou (mandou, recusou ou não pôde). A tela lê a hora no Painel (`owner_tried_at`).
  TENTOU_O_DONO = 'owner_private_tried'.freeze
  # O motivo é uma frase curta; o que passar disso é cortado.
  MOTIVO_MAXIMO = 500

  module_function

  # true só para quem gravou primeiro.
  def reservar!(comentario)
    reivindicar!(comentario, LIDO).present?
  end

  # O que a IA escolheu, com que certeza e por quê, na linha `ai_seen` do comentário (#2424): a auditoria de cada
  # decisão, também da que não age (sem certeza).
  def decisao!(comentario, avaliacao)
    linha(comentario, LIDO).update_all( # rubocop:disable Rails/SkipsModelValidations
      ai_decision: avaliacao.escolha, ai_confidence: avaliacao.certeza, ai_reason: avaliacao.motivo.to_s.first(MOTIVO_MAXIMO).presence
    )
  end

  # #4009: o assunto do comentário da pessoa próxima, gravado uma vez. Devolve o que ficou gravado. A certeza é cortada, nunca
  # arredondada para cima: 0,6996 não vira a mínima. `ai_reason` guarda só a impressão digital do texto que a IA leu. Só quem
  # reservou o comentário (`ai_seen`) chega aqui.
  def assunto!(comentario, texto, resposta)
    Crm::MetaAdsCommentAction.record!(account: Account.find(comentario.account_id), network: comentario.network,
                                      comment_id: comentario.comment_id, action: ASSUNTO, actor: ACTOR, ad_id: comentario.ad_id,
                                      ai_decision: resposta['assunto'], ai_confidence: resposta['certeza'].floor(3),
                                      ai_reason: Digest::SHA256.hexdigest(texto.to_s))
    assunto(comentario, texto)
  end

  # { 'assunto' =>, 'certeza' => } já gravado, ou nil. O comentário editado depois da pergunta (o Facebook deixa) não tem mais
  # certeza nenhuma: fica com o dono.
  def assunto(comentario, texto)
    decisao, certeza, lido = linha(comentario, ASSUNTO).order(:id).pick(:ai_decision, :ai_confidence, :ai_reason)
    { 'assunto' => decisao, 'certeza' => lido == Digest::SHA256.hexdigest(texto.to_s) ? certeza.to_f : 0.0 } if decisao
  end

  # Quantas respostas públicas a IA já deu na conta: escolhe a frase da vez, para não repetir a mesma em seguida.
  def vez(account_id)
    acoes(account_id).where(action: 'reply').count
  end

  # Só para as ações únicas (ai_seen, private_reply): a linha gravada só para quem gravou primeiro; senão, false.
  def reivindicar!(comentario, acao)
    registrar!(comentario, acao)
  rescue ActiveRecord::RecordNotUnique
    false
  end

  # Uma linha por comentário: o webhook reenviado não conta duas vezes (o Esperando conta comentários distintos, então a
  # corrida rara entre dois reenvios ao mesmo tempo também não).
  def sem_cuidado!(comentario)
    linha(comentario, SEM_CUIDADO).exists? || gravar!(comentario, SEM_CUIDADO)
  end

  # recusa: o código e o subcódigo da Meta no privado recusado (#2307), para o Painel dizer quando foi falta de permissão.
  # motivo: uma marca nossa em `ai_reason` (DESLIGADO_NA_FILA, PROXIMA_NA_FILA), nunca texto de terceiro.
  def gravar!(comentario, acao, conversation: nil, recusa: {}, motivo: nil)
    registrar!(comentario, acao, conversation: conversation, motivo: motivo, **recusa)
    true
  end

  # #4010: quem passa a esperar o limite de mensagens por hora da Meta, `[[comentario, lugar]]`, numa gravação só; quem já espera fica como
  # está. A linha guarda o lugar da pessoa (EsperaDoLimite::Lugar, só ids e valores simples) em `ai_reason`: é daqui que a fila se
  # refaz se o Redis se perder.
  def gravar_esperas!(account_id, esperas)
    ja_esperam = acoes(account_id).where(action: NA_FILA, comment_id: esperas.map { |comentario, _| comentario.comment_id.to_s })
                                  .pluck(:network, :comment_id).to_set
    linhas = esperas.reject { |comentario, _| ja_esperam.include?([comentario.network, comentario.comment_id.to_s]) }.map do |comentario, lugar|
      { account_id: account_id, network: comentario.network, comment_id: comentario.comment_id.to_s, action: NA_FILA, actor: ACTOR,
        ad_id: comentario.ad_id, ai_reason: lugar, at: Time.current }
    end
    Crm::MetaAdsCommentAction.insert_all!(linhas) if linhas.any? # rubocop:disable Rails/SkipsModelValidations
  end

  def esperando?(comentario)
    linha(comentario, NA_FILA).exists?
  end

  # Os lugares de quem espera na conta, em lotes: só os ids ficam na memória.
  def lugares_da_espera(account_id, lote:)
    acoes(account_id).where(action: NA_FILA).where.not(ai_reason: nil).order(:id).ids.each_slice(lote) do |ids|
      yield Crm::MetaAdsCommentAction.where(id: ids, action: NA_FILA).pluck(:ai_reason)
    end
  end

  # O privado em resposta a comentário (2º nível, #2454) que a Meta recusou: o código e o subcódigo dela, sem texto, para
  # consulta (o InstagramPrivateReply grava a mesma linha no Instagram).
  def recusa_do_privado!(comentario, codigo:, subcodigo:)
    Crm::MetaAdsCommentAction.record!(account: Account.find(comentario.account_id), network: comentario.network,
                                      comment_id: comentario.comment_id, action: 'private_reply_failed', actor: ACTOR,
                                      ad_id: comentario.ad_id, meta_error_code: codigo, meta_error_subcode: subcodigo)
  end

  # Dos comentários `ids`, os da Página que tiveram o privado recusado pela Meta por falta de permissão (#2307,
  # Rede.sem_permissao?): o Painel diz isso no "Esperando você". No Instagram o privado não depende disso.
  def sem_permissao(account_id, ids)
    acoes(account_id).where(network: 'facebook', action: 'private_reply_failed', comment_id: ids.map(&:to_s))
                     .pluck(:comment_id, :meta_error_code, :meta_error_subcode)
                     .filter_map { |id, codigo, subcodigo| id if Crm::MetaAds::ComentariosIa::Rede.sem_permissao?(codigo, subcodigo) }
                     .to_set
  end

  # true só para quem reservou primeiro: a mesma pessoa, no mesmo post, recebe um privado só. O mesmo comentário que já
  # a reservou (o job tentando de novo depois de um limite da Meta, #2454) segue com ela.
  def reservar_pessoa!(comentario)
    Crm::MetaAdsCommentPerson.create!(pessoa(comentario).merge(comment_id: comentario.comment_id.to_s))
    true
  rescue ActiveRecord::RecordNotUnique
    Crm::MetaAdsCommentPerson.exists?(pessoa(comentario).merge(comment_id: comentario.comment_id.to_s))
  end

  # A reserva da pessoa feita por este comentário, achada só pelo comentário (o job, esgotado, não tem o autor lido).
  def soltar_pessoa_do_comentario!(comentario)
    Crm::MetaAdsCommentPerson.where(account_id: comentario.account_id, network: comentario.network, post_id: comentario.post_id.to_s,
                                    comment_id: comentario.comment_id.to_s).delete_all
  end

  # #3489, o privado que o dono pediu: :nova só para quem reservou agora (e só essa quem reservou pode soltar); :existente quando a
  # pessoa já estava reservada por este mesmo comentário (sobra de um envio que morreu: o envio em si é travado pela linha
  # `private_reply`); nil quando outro comentário dela neste post já tem o privado.
  def reservar_pessoa_do_dono!(comentario)
    Crm::MetaAdsCommentPerson.create!(pessoa(comentario).merge(comment_id: comentario.comment_id.to_s))
    :nova
  rescue ActiveRecord::RecordNotUnique
    :existente if Crm::MetaAdsCommentPerson.exists?(pessoa(comentario).merge(comment_id: comentario.comment_id.to_s))
  end

  # #3489: o pedido do dono terminou. Uma linha por comentário; cada pedido troca a hora.
  # `enviou` e `ja_enviou`: a Meta chegou a ser chamada, neste pedido e antes dele (MarcaDoPedido).
  def tentou_pelo_dono!(comentario, **)
    Crm::MetaAds::ComentariosIa::MarcaDoPedido.acabou!(comentario, **)
  end

  # A Meta recusou o privado: a pessoa pode receber pelo próximo comentário. Só a reserva deste comentário sai.
  def soltar_pessoa!(comentario)
    Crm::MetaAdsCommentPerson.where(pessoa(comentario)).where(comment_id: comentario.comment_id.to_s).delete_all
  end

  def pessoa(comentario)
    { account_id: comentario.account_id, network: comentario.network, post_id: comentario.post_id.to_s,
      from_id: comentario.from_id.to_s }
  end

  # A reserva do privado cuja chamada nunca saiu (o processo morreu antes), de qualquer autor, como no #2196.
  def soltar_abandonada!(comentario)
    Crm::MetaAdsCommentAction.where(account_id: comentario.account_id, network: comentario.network, comment_id: comentario.comment_id,
                                    action: 'private_reply', attempted_at: nil, confirmed_at: nil)
                             .where(at: ...Crm::MetaAdsCommentAction::RESERVED_TTL.ago).delete_all
  end

  def registrar!(comentario, acao, conversation: nil, codigo: nil, subcodigo: nil, motivo: nil) # rubocop:disable Metrics/ParameterLists
    Crm::MetaAdsCommentAction.record!(account: Account.find(comentario.account_id), network: comentario.network,
                                      comment_id: comentario.comment_id, action: acao, actor: ACTOR, ad_id: comentario.ad_id,
                                      conversation: conversation, meta_error_code: codigo, meta_error_subcode: subcodigo, ai_reason: motivo)
  end

  # O privado deste comentário chegou a ser mandado à Meta (`attempt!`): pode ter saído, mesmo sem confirmação.
  def chamou_a_meta?(comentario)
    linha(comentario, 'private_reply').where.not(attempted_at: nil).exists?
  end

  # O mesmo, da IA ou da equipe (#4010): enquanto a pessoa espera a vez na fila, alguém pode mandar o privado à mão.
  def alguem_chamou_a_meta?(comentario)
    privado_de_alguem(comentario).where.not(attempted_at: nil).exists?
  end

  # A chamada deste privado está saindo agora, em outro processo: ainda não dá para dizer se saiu.
  def chamando_a_meta?(comentario)
    privado_de_alguem(comentario).where(confirmed_at: nil, failed_at: nil)
                                 .exists?(attempted_at: Crm::MetaAdsCommentAction::IN_FLIGHT.ago..)
  end

  def privado_de_alguem(comentario)
    Crm::MetaAdsCommentAction.where(account_id: comentario.account_id, network: comentario.network, comment_id: comentario.comment_id.to_s,
                                    action: 'private_reply')
  end

  # A conversa nasce depois da reivindicação: o id dela entra na linha.
  def vincular!(comentario, acao, conversation)
    linha(comentario, acao).update_all(conversation_id: conversation.id) # rubocop:disable Rails/SkipsModelValidations
  end

  def soltar!(comentario, acao)
    linha(comentario, acao).delete_all
  end

  # O dono mandou o privado do agente (#3489, CuidarPeloDono): o que a IA tinha deixado com ele no comentário ("não cuidei",
  # "pergunta", "não era o caso"…) deixa de valer. Sem isso, o Esperando continuaria contando um comentário que já tem resposta, e o
  # Painel mostraria o motivo de antes, não o resultado de agora. A leitura (`ai_seen`) e o privado ficam.
  def soltar_com_o_dono!(comentario)
    linha_do_comentario(comentario).where(action: Crm::MetaAds::ComentariosIa::Esperando::COM_O_DONO + [SEM_CUIDADO]).delete_all
  end

  # O mesmo, por linha (#4010): o que estava com o dono antes de o comentário entrar na fila só sai quando a vez acaba, sem levar o
  # motivo novo.
  def motivos_antes_da_espera(comentario)
    linha_do_comentario(comentario).where(action: Crm::MetaAds::ComentariosIa::Esperando::COM_O_DONO + [SEM_CUIDADO])
                                   .where(id: ...linha(comentario, NA_FILA).minimum(:id)).ids
  end

  # A vez já teve desfecho, gravado depois de o comentário entrar na fila, e o processo morreu antes de ele sair dela.
  def teve_desfecho_na_fila?(comentario)
    linha_do_comentario(comentario).where(action: Crm::MetaAds::ComentariosIa::Esperando::COM_O_DONO)
                                   .exists?(id: linha(comentario, NA_FILA).minimum(:id)..)
  end

  def soltar_motivos!(comentario, ids)
    linha_do_comentario(comentario).where(id: ids).delete_all
  end

  # A conversa que o motivo de antes já abriu para a equipe (a mais recente), ou nil.
  def conversa_do_dono(comentario)
    linha_do_comentario(comentario).where(action: Crm::MetaAds::ComentariosIa::Esperando::COM_O_DONO).where.not(conversation_id: nil)
                                   .order(:id).last&.conversation
  end

  def linha_do_comentario(comentario)
    acoes(comentario.account_id).where(network: comentario.network, comment_id: comentario.comment_id)
  end

  def linha(comentario, acao)
    acoes(comentario.account_id).where(network: comentario.network, comment_id: comentario.comment_id, action: acao)
  end

  def acoes(account_id)
    Crm::MetaAdsCommentAction.where(account_id: account_id, actor: ACTOR)
  end
end
