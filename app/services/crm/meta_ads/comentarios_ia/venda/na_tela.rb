# Vender na conversa (#4010): o que a tela do cuidado mostra da venda (`sale`). nil com a chave desligada, e o painel fica como antes.
#
# - `available`: quem olha pode começar a vender aqui. Falso esconde "O que você vende?"; o texto já escrito continua legível.
# - `entry`: quem vai responder o Direct depois do toque ({ action, name }, ComoEntra). A tela manda de volta o que mostrou.
# - `last_text`: o que ela vendeu por último nesta caixa, para o campo de um post novo já vir escrito.
# - `waiting`: quem espera uma pessoa, das pessoas deste post (Esperando). `wanted`: quantas quiseram comprar. `direct_stopped`: há post vendendo
#   nesta caixa, e ninguém responde o Direct.
# - `request`: o "Começar a vender" que o servidor ficou de tentar (Pedido). Quem o põe é o controller (VendeNaConversa).
# - `attendant`: quem responde o Direct agora. `only_welcomes`: parou de vender, e ela só recebe quem escreve e passa para a equipe.
class Crm::MetaAds::ComentariosIa::Venda::NaTela
  VENDA = Crm::MetaAds::ComentariosIa::Venda

  def initialize(painel:, account_user:, pode_mudar:)
    @painel = painel
    @account_user = account_user
    @pode_mudar = pode_mudar
    @inbox = painel.caixa_do_direct
  end

  def payload
    return unless VENDA::Ativa.ligada?(@account_user.account)

    care = @painel.cuidado
    { available: disponivel?, sells_text: care&.sells_text.to_s, selling_since: care&.selling_since&.iso8601,
      broken_link: Array(care&.sells_excerpts).any? { |trecho| trecho['kind'] == 'broken_link' },
      entry: (entrada if disponivel?), attendant: atendente, last_text: (ultimo_texto if disponivel?), direct_stopped: parado? }.merge(pessoas(care))
  end

  private

  def disponivel?
    return @disponivel if defined?(@disponivel)

    @disponivel = @pode_mudar && VENDA::Ativa.pode_oferecer_a_venda?(inbox: @inbox, account_user: @account_user)
  end

  def pessoas(care)
    return { waiting: [], wanted: 0 } if care.nil?

    esperando = VENDA::Esperando.new(account_user: @account_user, care: care)
    { waiting: esperando.call, wanted: esperando.quiseram_comprar }
  end

  def ultimo_texto
    Crm::MetaAdsCommentCare.where(account_id: @inbox.account_id, inbox_id: @inbox.id).where.not(sells_text: [nil, ''])
                           .order(updated_at: :desc).pick(:sells_text).to_s
  end

  def parado?
    @inbox.present? && VENDA::Ativa.direct_parado?(@inbox)
  end

  def entrada
    quem = VENDA::ComoEntra.new(@inbox).entrada
    { action: quem.acao, name: quem.nome }
  end

  def atendente
    agente = Autonomia::Agents::QuemResponde.porta_da_caixa(@inbox)&.agent
    return if agente.nil? || Crm::MetaAds::ComentariosIa::Porta.motivo_do(agente).present?

    { id: agente.id, name: agente.name, only_welcomes: VENDA::Ativa.sem_nada_a_dizer?(agente, @inbox) }
  end
end
