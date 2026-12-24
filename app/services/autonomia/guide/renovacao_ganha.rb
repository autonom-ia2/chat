# Guardar a apólice nova de um seguro fecha como ganho o card da renovação do anterior, se ele estava aberto
# (`Carteira::Renovacao::Ligar`). O seguro, o card e a história voltam no desfazer. A venda que o funil informa à Meta ou
# ao Google e o carimbo que a compra dá, não: só aí o Guia pede o toque (#4167), e o cartão conta o que vai junto.
class Autonomia::Guide::RenovacaoGanha < Autonomia::Guide::RegraDoPedido
  ACAO = 'POST relacionamentos/seguros'.freeze
  REGRAS = { ACAO => :ganha_e_nao_volta? }.freeze
  # Com uma destas datas, a renovação do seguro já terminou ou saiu do quadro.
  SEM_CARD_A_FECHAR = %i[cancelado_em nao_renovou_em renovado_em renovacao_card_removido_em].freeze

  # A frase do cartão, ou nil. `quem` é quem vai confirmar, como as policies recebem.
  def self.aviso(account, acao, dados, quem)
    return unless dados && acao.to_s == ACAO

    regra = new(account, acao, dados)
    regra.aviso(quem) if regra.ganha_e_nao_volta?
  end

  def ganha_e_nao_volta? = card.present? && (informada_a.any? || da_carimbo?)

  def aviso(quem)
    nome = anterior.contact.name.presence if ContactPolicy.new(quem, anterior.contact).show?
    [texto(nome ? 'de_alguem' : 'sem_nome', nome: nome), (texto(informada_a.join('_e_')) if informada_a.any?),
     (texto('fidelidade') if da_carimbo?)].compact.join(' ')
  end

  private

  # O turno do Guia roda num job, sem o pacote de palavras da conta: ela lê "fechada" ou "implantada", como no card.
  def texto(chave, **valores)
    ::Autonomia::Segmentos::Pacotes.with(account) { I18n.t("autonomia.guide.renovacao_ganha.#{chave}", **valores) }
  end

  def anterior
    @anterior ||= ::Carteira::Apolice.find_by(account_id: account.id, id: numero(valores['anteriorId']))
  end

  # O card que este pedido fecha como ganho: os mesmos casos de `Ligar#renovar`. No funil que não conta como venda, o
  # card fica resolvido, e nada disto sai.
  def card
    return if anterior.nil? || anterior.slice(*SEM_CARD_A_FECHAR).values.any?

    aberto = anterior.crm_card
    aberto if aberto&.open? && aberto.pipeline.counts_as_sale?
  end

  # O funil informa a venda, e ela chega: sem o clique do anúncio, ou sem por onde mandar, o envio é descartado (os jobs
  # `Crm::MetaCapi::DispatchJob` e `Crm::GoogleOffline::RecordJob`), e o cartão diria o que não acontece.
  def informada_a
    @informada_a ||= [('meta' if informa?('meta_sync') && (pelo_whatsapp? || pelo_site?)),
                      ('google' if informa?('google_sync') && ::Crm::GoogleOffline::GclidResolver.resolve(card))].compact
  end

  def informa?(onde) = card.pipeline.informa_conversao?(onde, 'won')

  # O clique chegou por uma caixa oficial do WhatsApp, a única que informa a Meta.
  def pelo_whatsapp?
    ::Crm::MetaCapi::CtwaClidResolver.sources(card).any? { |clique| ::Crm::MetaCapi::InboxCredentials.reportable?(clique.conversation.inbox) }
  end

  # O clique do botão do site vai ao Pixel do funil, com a conexão de anúncios da conta ou o token da caixa.
  def pelo_site?
    pixel = card.pipeline.metadata.dig('meta_sync', 'pixel_id')
    return false if pixel.blank? || ::Crm::MetaCapi::WebsiteSignalResolver.resolve(card).blank?

    ::Crm::MetaAdsConnection.active_for(account.id)&.sends_to_pixel?(pixel) || token_da_caixa?
  end

  def token_da_caixa?
    ::Crm::MetaCapi::InboxCredentials.for(card.primary_conversation&.inbox || card.inbox)[:access_token].present?
  end

  # Como `Fidelidade::DarPelaCompra`: o card sem pessoa, sem valor ou de outra moeda não dá nada.
  def da_carimbo?
    return false if card.contact_id.nil?

    programa = ::Fidelidade::Programa.da_conta(account)
    programa.present? && programa.conta_a_compra?(Time.current, card.currency) && programa.da_compra(card.value_cents).positive?
  end
end
