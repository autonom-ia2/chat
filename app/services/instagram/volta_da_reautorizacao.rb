# Para onde volta a reautorização do Instagram que saiu de Anúncios da Meta (#2199/#2196), de Seus posts (#2304), do
# cuidado dos comentários (#3492) ou da conversa que nasceu de um comentário (#4093): a tela e a aba do purpose, da lista
# fixa (Instagram::IntegrationHelper::REAUTH_PURPOSES). O state já foi conferido (assinatura, purpose e ids só com
# dígitos, em Instagram::Testers::OauthBinding): o caminho sai só de modelos fixos, com a conta do `sub` e o canal da
# caixa (o perfil de Seus posts é `instagram-<id do canal>`). No purpose com `resultado: true`, `conexao=ok|nao_deu` diz
# à tela se deu certo, e a falha também volta para ela, em vez da tela de nova caixa.
class Instagram::VoltaDaReautorizacao
  def initialize(payload)
    @payload = payload
    @purpose = Instagram::IntegrationHelper::REAUTH_PURPOSES[payload['purpose']].to_h
  end

  def caminho(canal_id:, conexao: 'ok')
    ids = Instagram::Testers::OauthBinding::RETURN_IDS.keys.index_with { |id| @payload[id.to_s] }.merge(canal_id: canal_id)
    path = format(@purpose.fetch(:return_path, 'campaigns/meta-ads'), ids)
    ["/app/accounts/#{@payload['sub']}/#{path}", query(ids, conexao)].compact.join('?')
  end

  # Sem a caixa (apagada no meio do login), o anúncio volta assim mesmo; Seus posts e o post precisam do canal para achar o
  # perfil: sem ele, Seus posts, que mostra os perfis que ainda existem.
  def caminho_da_falha
    return unless @payload['return_to'] == 'meta_ads' && @purpose[:resultado]

    canal_id = Inbox.find_by(id: @payload['inbox_id'], account_id: @payload['sub'], channel_type: 'Channel::Instagram')&.channel_id
    return "/app/accounts/#{@payload['sub']}/seus-posts" if canal_id.nil? && @purpose[:return_query].to_s.include?('%<canal_id>')

    caminho(canal_id: canal_id, conexao: 'nao_deu')
  end

  private

  def query(ids, conexao)
    partes = [@purpose[:return_query] && format(@purpose[:return_query], ids)]
    partes << "anuncio=#{ids[:ad_id]}" if ids[:ad_id] && !@purpose[:return_path]
    partes << "conexao=#{conexao}" if @purpose[:resultado]
    partes.compact.join('&').presence
  end
end
