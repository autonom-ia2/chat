# A resposta pública da conta num comentário do Instagram, uma vez só (#4059). Quando a confirmação da Meta se perde (rede, 5xx), a resposta
# pode ter saído. Sem o id dela gravado (`page_reply`), a releitura não a reconhece como da conta quando ela vem sem `from`
# (Crm::MetaAds::InstagramCommentThreads): a tela diria que não saiu, e a pessoa mandaria a segunda. Então:
#
# - antes de mandar, lembra a tentativa por LEMBRAR (a hora e a impressão digital do texto, nunca o texto): vale também se a requisição for
#   cortada no meio;
# - sem a confirmação, procura no comentário uma resposta igual, feita depois da tentativa e que não é de outra pessoa. Achou: é ela, e o
#   envio valeu;
# - não achou: no envio seguinte, procura de novo antes de mandar. Se a primeira tinha saído com outro texto, a de agora não vai: volta como
#   sem confirmação, e quem chama relê e vê o comentário já respondido. Sem conseguir procurar, também não manda: volta a falha da procura;
# - confirmada, guarda o id por LEMBRAR: o mesmo pedido de novo (a nossa resposta é que se perdeu até o navegador) devolve a que já está lá.
class Instagram::RespostaPublica
  LEMBRAR = 1.hour
  # Entre o nosso relógio e o da Meta.
  FOLGA = 1.minute
  # Segundos da procura: ela roda dentro da requisição, depois de uma ida à Meta que já demorou.
  PRAZO = 4
  Result = Meta::AdsGraphClient::Result

  # A procura não terminou: não se sabe se a resposta saiu, nem de quem ela é.
  class SemLeitura < StandardError
    attr_reader :resultado

    def initialize(resultado)
      @resultado = resultado
      super('a Meta não respondeu à procura')
    end
  end

  # client: o de quem chama. ad_id, user e actor: os da linha `page_reply`.
  def initialize(channel, client:, ad_id: nil, user: nil, actor: 'user')
    @channel = channel
    @client = client
    @do_registro = { ad_id: ad_id, user: user, actor: actor }
  end

  # O Result do cliente; ok, com o id da resposta em `data` e já gravado. a_quem: o comentário escolhido, quando ele é uma resposta e o envio
  # vai para o de cima (comment_id): a mesma frase para duas pessoas do mesmo fio são dois envios.
  def enviar(comment_id, texto, a_quem: comment_id)
    @chave = "instagram:resposta_publica:#{@channel.id}:#{a_quem}"
    da_vez = { digital: digital(texto), desde: Time.current }
    anterior = Rails.cache.read(@chave)
    return mandar(comment_id, texto, da_vez, nil) if anterior.nil?

    mesmo_texto = anterior[:digital] == da_vez[:digital]
    return depois_da_confirmada(comment_id, texto, da_vez, (anterior[:id] if mesmo_texto)) if anterior[:id]

    id = publicada(comment_id, anterior)
    return ja_saiu(id, anterior, mesmo_texto) if id

    mandar(comment_id, texto, mesmo_texto ? anterior : da_vez, anterior)
  rescue SemLeitura => e
    e.resultado
  end

  private

  # A última já foi confirmada: nada em dúvida. confirmada: o id da resposta com este mesmo texto, que a Meta já confirmou.
  def depois_da_confirmada(comment_id, texto, da_vez, confirmada)
    return com_o_id(confirmada) if confirmada && no_ar?(confirmada)

    mandar(comment_id, texto, da_vez, nil)
  end

  # Apagada no Instagram, a pessoa pode mandar a mesma outra vez.
  def no_ar?(id)
    lida = procura.comment(id)
    return false if lida.missing_object?

    lido(lida).present?
  end

  def mandar(comment_id, texto, da_vez, anterior)
    lembrar(da_vez)
    resultado = @client.reply(comment_id, texto)
    return confirmar(resultado, da_vez) if resultado.ok
    return resultado.tap { lembrar(anterior) } unless pode_ter_saido?(resultado)

    id = publicada_agora(comment_id, da_vez)
    id ? ja_saiu(id, da_vez, true) : resultado
  end

  # Sem conseguir procurar, vale o que o envio disse: não se sabe.
  def publicada_agora(comment_id, tentativa)
    publicada(comment_id, tentativa)
  rescue SemLeitura
    nil
  end

  # Recusada pela Meta, a de agora não conta: volta a valer só a que já estava em dúvida.
  def lembrar(tentativa)
    tentativa ? Rails.cache.write(@chave, tentativa, expires_in: LEMBRAR) : Rails.cache.delete(@chave)
  end

  def com_o_id(id)
    Result.new(ok: true, http_code: 200, data: { 'id' => id })
  end

  def ja_saiu(id, tentativa, mesmo_texto)
    confirmado = confirmar(com_o_id(id), tentativa)
    mesmo_texto ? confirmado : Result.new(ok: false, http_code: nil, error_message: 'a resposta anterior já estava publicada')
  end

  def confirmar(resultado, tentativa)
    id = resultado.data.to_h['id']
    lembrar(id.present? ? tentativa.slice(:digital).merge(id: id) : nil)
    Crm::MetaAdsCommentAction.record_reply(account: @channel.account, reply_id: id, **@do_registro)
    resultado
  end

  # Recusa da Meta (4xx) é certeza de que não saiu.
  def pode_ter_saido?(resultado)
    resultado.network_error? || !resultado.http_code.to_i.between?(400, 499)
  end

  def procura
    @procura ||= Instagram::CommentsClient.new(@channel, timeout: PRAZO)
  end

  def lido(resultado)
    resultado.ok ? resultado.data.to_h : raise(SemLeitura, resultado)
  end

  # O id da resposta que saiu naquela tentativa, ou nil. Levanta SemLeitura.
  def publicada(comment_id, tentativa)
    iguais = Array(lido(procura.replies(comment_id))['data']).select { |resposta| da_tentativa?(resposta, tentativa) }
    sem_as_conhecidas(iguais).find { |resposta| !de_outra_pessoa?(resposta) }.to_h['id']&.to_s
  end

  # Sem `from`, a Meta ainda diz o @ de quem escreveu. Diferente do da caixa, confere com o de agora: a conta pode ter trocado de @.
  def de_outra_pessoa?(resposta)
    return false if resposta['from'].present?

    autor = arroba_de(resposta)
    return false if autor.blank? || autor == @channel.provider_name

    autor != lido(procura.username)['username']
  end

  # nil quando a Meta não diz o @ nesta leitura (erro do pedido, não da rede).
  def arroba_de(resposta)
    lida = procura.comment_username(resposta['id'])
    lido(lida)['username'] unless lida.object_error?
  end

  def da_tentativa?(resposta, tentativa)
    autor = resposta.dig('from', 'id')
    hora = Time.zone.parse(resposta['timestamp'].to_s)
    (autor.blank? || autor.to_s == @channel.instagram_id.to_s) && hora.present? && hora >= tentativa[:desde] - FOLGA &&
      digital(resposta['text']) == tentativa[:digital]
  end

  # Outra resposta igual, já confirmada antes, não é a desta tentativa.
  def sem_as_conhecidas(respostas)
    conhecidas = Crm::MetaAdsCommentAction.where(account_id: @channel.account_id, network: 'instagram', action: 'page_reply',
                                                 comment_id: respostas.map { |resposta| resposta['id'].to_s }).pluck(:comment_id)
    respostas.reject { |resposta| conhecidas.include?(resposta['id'].to_s) }
  end

  # Sem contar espaços e quebras de linha, que a Meta pode arrumar.
  def digital(texto)
    Digest::SHA256.hexdigest(texto.to_s.split.join(' '))
  end
end
