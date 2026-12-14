# O último anúncio que o cliente clicou (#3474), o que `card.anuncio` lê: o mais recente entre o formulário de anúncio
# da Meta (`metadata.meta_lead_form.ad_name`, #2702, datado por `captured_at`) e os cliques de anúncio do card
# (datados por `touched_at`; o clique que abriu o WhatsApp). Quem entrou por um anúncio e depois clicou em outro vale o
# segundo; o formulário não ganha só por existir. Sem data, conta como o mais antigo (o toque legado); empatando, vale o
# formulário. Toque que não é anúncio (publicação, link do site, divulgação) não conta, pela mesma regra do resto do CRM
# (Crm::AnuncioDeOrigem). Quem pode ver o anúncio é conferido por quem chama (Valores::PROTEGIDOS); aqui só se lê.
#
# O nome do clique é o mesmo que a tela de Anúncios da Meta mostra (Crm::MetaAds::Panel::Report#ad_look): o do cadastro
# de anúncios da conta (Crm::MetaAdObject, pelo id do anúncio do toque, que a coleta diária e o Crm::MetaAds::NameResolver
# preenchem quando a conta tem conexão de anúncios); sem ele, o `ad_name` gravado no toque (Crm::MetaAds::TouchEnricher,
# também só com conexão); sem os dois, o título que veio no clique (`headline`). A conta sem conexão (Anúncios sem login,
# #1960) nunca tem o nome da Meta: o cadastro dela só guarda a foto do clique, sem nome, e a tela mostra o título.
#
# Saiu de `Valores`, que segue sendo a porta dos caminhos.
module Autonomia::Automacao::Valores::Anuncio
  module_function

  # O nome do último anúncio clicado pelo cliente, ou nil.
  def do_card(card)
    candidatos = [*do_formulario(card), *dos_toques(card)]
    candidatos.each_with_index.max_by { |(_nome, quando), posicao| [quando.to_s, -posicao] }&.first&.first
  end

  # [[nome, data]] do formulário de anúncio, ou nada.
  def do_formulario(card)
    formulario = card.metadata.to_h['meta_lead_form'].to_h
    [[formulario['ad_name'], formulario['captured_at']]] if formulario['ad_name'].present?
  end

  # [[nome, data]] dos toques de anúncio que têm nome.
  def dos_toques(card)
    toques = toques_de(card).select { |toque| ::Crm::AnuncioDeOrigem.fonte_de_anuncio(toque) }
    toques.zip(nomes(card.account_id, toques)).filter_map { |toque, nome| [nome, toque['touched_at']] if nome.present? }
  end

  # O nome de cada toque, na ordem: o do cadastro pelo id do anúncio, senão o gravado no toque, senão o título do clique.
  # O nome sai do próprio toque (não de outros cliques do mesmo anúncio), para o card e a lista do editor darem o mesmo
  # texto a cada clique. Uma consulta ao cadastro para todos os toques.
  def nomes(account_id, toques)
    ids = toques.map { |toque| id_do_anuncio(toque) }
    cadastro = nomes_do_cadastro(account_id, ids.compact.uniq)
    toques.zip(ids).map do |toque, id|
      [cadastro[id], toque['ad_name'], toque['headline']].find(&:present?)&.to_s&.first(::Crm::MetaAdObject::NAME_LIMIT)
    end
  end

  def nomes_do_cadastro(account_id, ids)
    return {} if ids.empty?

    ::Crm::MetaAdObject.where(account_id: account_id, meta_object_id: ids).where.not(name: nil).pluck(:meta_object_id, :name).to_h
  end

  # O id do anúncio do toque: o `source_id` do clique para o WhatsApp, Messenger ou Direct, ou o `utm_content` do site.
  def id_do_anuncio(toque)
    ::Crm::MetaAds::TouchEnricher.ids_by_type(toque)['ad']&.first
  end

  # Os toques das conversas do card: a lista (`campaign_touches`) e a origem (`campaign`, onde o toque antigo mora só).
  def toques_de(card)
    conversas = [*card.linked_conversations, card.primary_conversation].compact.uniq(&:id)
    conversas.flat_map { |conversa| ::Crm::AnuncioDeOrigem.toques_de(conversa.additional_attributes.to_h) }
  end
end
