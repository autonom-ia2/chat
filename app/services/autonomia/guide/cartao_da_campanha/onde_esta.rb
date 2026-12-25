# A campanha de um pedido que a pessoa já confirmou (#4085): se ela ainda está na conta, e a tela em que a pessoa a vê. A
# que alguém cancelou, apagou ou que falhou não conta: ela não vai sair.
class Autonomia::Guide::CartaoDaCampanha::OndeEsta
  RESULTADO = 'campaigns_journey_result'.freeze
  LISTA = 'campaigns_journey_index'.freeze
  # O canal, no nome que a tela do resultado usa.
  CANAIS = { ::Autonomia::Guide::CartaoDaCampanha::CaixaDoPedido::OFICIAL => 'whatsapp_official',
             ::Autonomia::Guide::CartaoDaCampanha::CaixaDoPedido::SMS => 'sms' }.freeze

  # `acao`: a do turno, como foi proposta. `desde`: quando a pessoa confirmou. `publico`: o confirmado (`Publico.escolhido`).
  def initialize(account, acao, desde: nil, publico: nil)
    @account = account
    @acao = acao.to_h
    @desde = desde
    @publico = publico
  end

  def de_campanha? = ::Autonomia::Guide::CartaoDaCampanha::LEITORES.key?(@acao['nome'])

  # A nova é a primeira a nascer depois do toque: outra pessoa pode criar uma de mesmo nome, antes ou depois. A de mesmo nome
  # para outras pessoas não é ela.
  def campanha
    @campanha ||= listas.filter_map { |lista| do_toque(lista).order(:id).find { |uma| !para_outros?(uma) } }.min_by(&:created_at)
  end

  # No formato dos botões de tela do Guia. A que ainda está sendo criada aparece no começo da lista.
  def tela
    canal, id = lugar
    return { 'route_name' => LISTA, 'params' => {}, 'highlight' => nil } if canal.nil?

    { 'route_name' => RESULTADO, 'params' => { 'channel' => canal, 'campaignId' => id.to_s }, 'highlight' => nil }
  end

  # Onde a campanha deste pedido está: a que ele muda, manda ou agenda, ou a nova com o mesmo nome, na mesma caixa.
  def listas
    id = @acao.dig('dados', 'caminho', 'id')
    return [emails.where(id: id)] if @acao['nome'].include?(' email_campaigns/')
    return [@account.campaigns.where(display_id: id)] if id

    corpo = @acao.dig('dados', 'corpo').to_h
    corpo = corpo['campaign'] if corpo['campaign'].is_a?(Hash)
    nome = corpo['title'].to_s
    [@account.campaigns, @account.whatsapp_api_campaigns.where.not(status: %i[cancelled failed])]
      .map { |lista| lista.where(title: [nome, nome.strip], inbox_id: corpo['inbox_id']) }
  end

  private

  def nova? = @acao.dig('dados', 'caminho', 'id').blank?
  def do_toque(lista) = @desde && nova? ? lista.where(created_at: @desde..) : lista

  # A que já existia é a do registro, com qualquer público.
  def para_outros?(uma)
    return false if @publico.nil? || !nova?

    lista = ::CampaignAudienceLink.find_by(campaign: uma)&.campaign_import_id
    ::Autonomia::Guide::CartaoDaCampanha::Publico.outro?(@publico, ::Autonomia::Guide::CartaoDaCampanha::Publico.escolhido(uma.audience, lista))
  end

  def emails = ::EmailCampaign.where.not(status: %i[canceled failed]).where(account_id: @account.id)

  def lugar
    case campanha
    when ::Campaign then [CANAIS[::Autonomia::Guide::CartaoDaCampanha::CaixaDoPedido.canal_de(campanha.inbox)], campanha.display_id]
    when ::WhatsappApiCampaign then ['whatsapp_api', campanha.id]
    when ::EmailCampaign then ['email', campanha.id]
    end
  end
end
