# Seus posts (#4059): os comentários sem resposta que não esperam ninguém, porque o post (ou o anúncio dele) está em Cuidar dos comentários e o
# painel os tira da fila: a IA já leu e não pedia resposta, está lendo agora, a equipe já atendeu no Direct, passaram de 7 dias. Sem isto, a
# lista dizia "2 comentários esperando você" e o painel, que estava tudo em dia.
#
# Quem decide é o Painel (#esperam, QuemEspera), com as linhas que SeusPosts::Esperando já leu: nenhuma chamada nova à Meta. Lido do banco a
# cada vez, como o privado: o que a IA fez agora já conta. Só os posts com cuidado e com alguém sem resposta custam consulta.
class SeusPosts::ForaDaEspera
  SEM_CONVERSA = ->(_conversation) { false }

  # linhas: { comment_id => { from_id:, momento:, texto:, post_id: } } (SeusPosts::Esperando).
  def initialize(account, canal, linhas)
    @account = account
    @canal = canal
    @rede = SeusPosts::Perfil.rede(canal)
    @linhas = linhas
  end

  # pendentes: { post_id => { ids:, anuncios: { ad_id => { ids: } } } }, sem quem já recebeu o privado (`privado`).
  def ids(pendentes, privado)
    return [] unless @account.feature_enabled?(Crm::MetaAds::ComentariosIa::Cuidar::FLAG)

    posts = pendentes.transform_values { |pendente| pendente[:ids] - privado }
    anuncios = pendentes.values.flat_map { |pendente| pendente[:anuncios].to_a }.to_h { |ad_id, anuncio| [ad_id.to_s, anuncio[:ids] - privado] }
    fora('post', posts) + fora('ad', anuncios)
  end

  # As mesmas pendentes, sem o `mais` de quem está em cuidado e só tem comentários de mais de 7 dias além dos lidos: o painel não os põe na
  # fila, e a lista não diz "ou mais".
  def sem_o_resto_antigo(pendentes)
    return pendentes unless @account.feature_enabled?(Crm::MetaAds::ComentariosIa::Cuidar::FLAG)

    posts = exatos('post', pendentes)
    anuncios = exatos('ad', pendentes.values.flat_map { |pendente| pendente[:anuncios].to_a }.to_h)
    posts.transform_values do |pendente|
      pendente[:anuncios] ? pendente.merge(anuncios: anuncios.slice(*pendente[:anuncios].keys)) : pendente
    end
  end

  private

  def exatos(kind, por_alvo)
    cuidados = em_cuidado(kind, por_alvo.select { |_id, pendente| pendente[:resto_antigo] }.keys)
    por_alvo.to_h { |id, pendente| [id, cuidados.include?(id.to_s) ? pendente.merge(mais: false) : pendente] }
  end

  def em_cuidado(kind, ids)
    return [] if ids.empty?

    Crm::MetaAdsCommentCare.where(account_id: @account.id, target_kind: kind, target_id: ids.map(&:to_s)).pluck(:target_id)
  end

  def fora(kind, por_alvo)
    com_alguem = por_alvo.select { |_id, ids| ids.any? { |id| @linhas.key?(id) } }
    return [] if com_alguem.empty?

    em_cuidado(kind, com_alguem.keys).flat_map do |alvo_id|
      ids = com_alguem[alvo_id].select { |id| @linhas.key?(id) }
      ids - painel(kind, alvo_id, ids).esperam(ids.filter_map { |id| linha(id) })
    end
  end

  # Só com figurinha ou foto: o painel não a mostra (Fonte), e a contagem também não.
  def linha(id)
    lida = @linhas[id]
    return unless lida[:texto]

    { id: id, network: @rede, momento: lida[:momento].presence && Time.zone.parse(lida[:momento]), from_id: lida[:from_id],
      inbox_id: @canal.inbox.id, post_id: lida[:post_id] }
  end

  def painel(kind, alvo_id, ids)
    alvo = { 'kind' => kind, 'networks' => [@rede], (kind == 'post' ? 'post_id' : 'ad_id') => alvo_id }
    fonte = Crm::MetaAds::ComentariosIa::Fonte.new({ @rede => { inbox_id: @canal.inbox.id, post_id: @linhas[ids.first][:post_id] } })
    Crm::MetaAds::ComentariosIa::Painel.new(account: @account, alvo: alvo, fonte: fonte, conversation_access: SEM_CONVERSA, viewer: nil)
  end
end
