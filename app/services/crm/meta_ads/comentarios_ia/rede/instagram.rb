# IA cuida dos comentários (#2212): as ações no Instagram, com os serviços do #2196.
#
# O privado com arquivo, link ou convite vai com botões (Mensagem, #3306), e "só para quem segue" começa pelo botão do
# caminho (Caminho). Se a Meta não aceitar os botões no primeiro privado, o mesmo texto sai sem eles (InstagramPrivateReply).
class Crm::MetaAds::ComentariosIa::Rede::Instagram
  REGISTRO = Crm::MetaAds::ComentariosIa::Registro

  def initialize(inbox, comentario)
    @inbox = inbox
    @comentario = comentario
  end

  def privado_disponivel?
    true
  end

  # Outro envio deste comentário (já feito, ou saindo agora em outra requisição): nada a fazer.
  OUTRO_ENVIO = %w[private_reply_done private_reply_retry].freeze

  # texto: a mensagem escrita pela IA para este comentário (#2458); sem ela, a do dono. A resposta dentro de um
  # comentário vai sem o anúncio (#2519): o Esperando conta por anúncio só o primeiro nível, como a lista mostra (a tela
  # do anúncio também não oferece "Não foi enviado" para resposta).
  def privado(care, texto: nil)
    resultado = care.caminho_na?('instagram') ? abrir_o_caminho(care) : enviar(mensagem(care).direta(texto))
    Crm::MetaAds::ComentariosIa::Rede::Envio.new(ok: true, conversation: resultado[:conversation])
  rescue Crm::MetaAds::InstagramPrivateReply::Error => e
    erro = OUTRO_ENVIO.include?(e.code) ? Crm::MetaAds::ComentariosIa::Rede::JA_FEITO : e.code
    Crm::MetaAds::ComentariosIa::Rede::Envio.new(ok: false, erro: erro, talvez_entregue: sem_confirmacao?, codigo: e.meta_code,
                                                 subcodigo: e.meta_subcode, http: e.meta_http)
  end

  def ler
    dados = na_meta(@comentario.comment_id)
    return if dados.nil? || de_outro_post?(dados)

    { text: dados['text'], from_name: dados.dig('from', 'username'), from_id: dados.dig('from', 'id')&.to_s }
  end

  # O texto do comentário que esta resposta responde (#2454), lido na Meta pelo id, como o `ler`. nil no comentário de
  # primeiro nível ou quando não dá para ler o de cima.
  # Lido uma vez por comentário (#2458): o Classificador e a Escrita leem o mesmo.
  def ler_pai
    return @ler_pai if defined?(@ler_pai)
    return if @comentario.parent_id.blank?

    @ler_pai = na_meta(@comentario.parent_id)&.dig('text')
  end

  # A legenda do post (#2424), ou nil. Meta fora do ar levanta Indisponivel, como o `ler`. Lida uma vez por comentário
  # (#2458): o Classificador e a Escrita leem a mesma.
  def legenda
    return @legenda if defined?(@legenda)
    return if @comentario.post_id.blank?

    resultado = cliente.caption(@comentario.post_id)
    raise Crm::MetaAds::ComentariosIa::Rede::Indisponivel if resultado.transient? || resultado.token_invalid? || resultado.scope_error?

    @legenda = (resultado.data.to_h['caption'] if resultado.ok)
  end

  # As imagens do post (#2454): a foto, as do carrossel ou a capa do vídeo (Imagens). Nenhuma quando não dá para ler; Meta
  # fora do ar levanta Indisponivel, como a `legenda`. prazo: segundos da ida à Graph (a leitura da foto roda dentro da
  # requisição); a Meta que não responde nele também é Indisponivel.
  def imagens(prazo: nil)
    return [] if @comentario.post_id.blank?

    leitor = prazo ? Instagram::CommentsClient.new(@inbox.channel, timeout: prazo) : cliente
    resultado = leitor.media(@comentario.post_id)
    raise Crm::MetaAds::ComentariosIa::Rede::Indisponivel if resultado.transient? || resultado.token_invalid? || resultado.scope_error?

    resultado.ok ? Crm::MetaAds::ComentariosIa::Imagens.do_instagram(resultado.data.to_h) : []
  end

  # O id da resposta fica gravado (`page_reply`), como na resposta da pessoa pelo painel (#2313): a Graph pode devolvê-la sem
  # `from`, e sem a linha ela pareceria um comentário de cliente esperando resposta.
  def responder(texto)
    resultado = cliente.reply(@comentario.comment_id, texto)
    if resultado.ok
      Crm::MetaAdsCommentAction.record_reply(account: @inbox.account, ad_id: @comentario.ad_id, reply_id: resultado.data.to_h['id'],
                                             actor: REGISTRO::ACTOR)
    end
    acao('reply') { resultado }
  end

  def esconder
    acao('hide') { cliente.hide(@comentario.comment_id, hidden: true) }
  end

  private

  def abrir_o_caminho(care)
    Crm::MetaAds::ComentariosIa::Caminho.abrir!(care: care, inbox: @inbox, comentario_id: @comentario.comment_id) { |pronta| enviar(pronta) }
  end

  def mensagem(care)
    Crm::MetaAds::ComentariosIa::Mensagem.new(care, network: 'instagram', channel: @inbox.channel)
  end

  def enviar(pronta)
    Crm::MetaAds::InstagramPrivateReply.new(@inbox.channel)
                                       .perform!(comment: comment, actor: REGISTRO::ACTOR, ad_id: (@comentario.ad_id unless @comentario.resposta?),
                                                 **pronta.compact)
  end

  # Token caído ou permissão tirada também tentam de novo: um problema da caixa não descarta, um a um, os comentários
  # da conta. Só o comentário que não existe mais (ou outra recusa dele) é descartado (nil).
  def na_meta(comment_id)
    resultado = cliente.comment(comment_id)
    raise Crm::MetaAds::ComentariosIa::Rede::Indisponivel if resultado.transient? || resultado.token_invalid? || resultado.scope_error?

    resultado.data.to_h if resultado.ok
  end

  # O InstagramPrivateReply marca `failed_at` quando a Meta não respondeu (rede, 5xx): o privado pode ter saído.
  def sem_confirmacao?
    Crm::MetaAdsCommentAction.where(network: 'instagram', comment_id: @comentario.comment_id.to_s, action: 'private_reply', confirmed_at: nil)
                             .where.not(failed_at: nil).exists?
  end

  # Como o `of_post?` do Facebook: o comentário lido tem de ser do post do evento (o cuidado é achado pelo post).
  def de_outro_post?(dados)
    media = dados.dig('media', 'id').to_s
    media.present? && @comentario.post_id.present? && media != @comentario.post_id.to_s
  end

  # Grava depois que a Meta aceitou: a resposta e o esconder não são únicos, e o `ai_seen` já garante um job só.
  def acao(nome)
    return false unless yield.ok

    REGISTRO.gravar!(@comentario, nome)
  end

  # O comentário no formato do webhook e da Graph, que o serviço do #2196 recebe. O `parent_id` diz a ele que é resposta
  # (2º nível, #2454).
  def comment
    dados = { 'id' => @comentario.comment_id, 'timestamp' => @comentario.momento&.iso8601,
              'from' => { 'id' => @comentario.from_id, 'username' => @comentario.from_name } }
    @comentario.resposta? ? dados.merge('parent_id' => @comentario.parent_id) : dados
  end

  def cliente
    @cliente ||= Instagram::CommentsClient.new(@inbox.channel)
  end
end
