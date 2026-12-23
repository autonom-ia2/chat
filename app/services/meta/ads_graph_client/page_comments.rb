# Comentários do post da Página por trás do anúncio (#2197). Entra no Meta::AdsGraphClient por `extend`, só nos clientes
# do Crm::MetaAds::FacebookComments: mesmas regras de token, versão e limpeza de erro. Sempre com o token da Página
# (pages_read_user_content para ler, pages_manage_engagement para responder, ocultar e apagar). Comentário de primeiro
# nível do mais novo para o mais antigo, com uma camada de respostas (o Facebook não aninha mais que isso), até
# REPLIES_LIMIT por comentário: anúncio raramente passa disso, e a casca não pagina respostas.
module Meta::AdsGraphClient::PageComments
  COMMENTS_PAGE_SIZE = 25
  REPLIES_LIMIT = 100
  COMMENT_FIELDS = 'id,from{id,name},message,attachment{type},created_time,is_hidden,can_hide,can_remove,can_comment'.freeze
  COMMENT_FIELDS_WITH_REPLIES = "#{COMMENT_FIELDS},comments.limit(#{REPLIES_LIMIT}){#{COMMENT_FIELDS}}".freeze

  # limit: comentários por página. Cuidar dos comentários lê mais de uma vez (Crm::MetaAds::ComentariosIa::Fonte).
  def self.post_comments_fields(limit)
    'permalink_url,comments.filter(toplevel).order(reverse_chronological)' \
      ".limit(#{limit}).summary(total_count){#{COMMENT_FIELDS_WITH_REPLIES}}"
  end

  POST_COMMENTS_FIELDS = post_comments_fields(COMMENTS_PAGE_SIZE).freeze

  # Token e nome da Página, pedidos com o token da pessoa.
  def page_access(page_id)
    get(page_id.to_s, fields: 'access_token,name')
  end

  # Primeira página, com o link do post e o total, numa chamada só.
  def post_comments(post_id, limit: COMMENTS_PAGE_SIZE)
    get(post_id.to_s, fields: Meta::AdsGraphClient::PageComments.post_comments_fields(limit))
  end

  def more_post_comments(post_id, after, limit: COMMENTS_PAGE_SIZE)
    get("#{post_id}/comments", fields: COMMENT_FIELDS_WITH_REPLIES, filter: 'toplevel', order: 'reverse_chronological',
                               limit: limit, after: after)
  end

  # O texto do post, para a IA que cuida dos comentários (#2424) saber do que o comentário fala.
  def page_post_message(post_id)
    get(post_id.to_s, fields: 'message')
  end

  # As imagens do post, para a leitura da foto da IA que cuida dos comentários (#2454): os anexos (com os de dentro do
  # álbum) e a full_picture.
  def page_post_media(post_id)
    get(post_id.to_s, fields: 'full_picture,attachments{media,subattachments{media}}')
  end

  # Um comentário, para o webhook `feed`, que chega só com os ids.
  def page_comment(comment_id)
    get(comment_id.to_s, fields: COMMENT_FIELDS)
  end

  # Sai como a Página, embaixo do comentário.
  def reply_comment(comment_id, message)
    post("#{comment_id}/comments", message: message)
  end

  def hide_comment(comment_id, hidden)
    post(comment_id.to_s, is_hidden: hidden)
  end

  def delete_comment(comment_id)
    request(:delete, comment_id.to_s)
  end
end
