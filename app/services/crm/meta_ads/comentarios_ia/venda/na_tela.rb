# Vender na conversa (#4010): o que a tela do cuidado mostra da venda (`sale`). nil com a chave desligada, e o painel fica como antes.
#
# - `available`: quem olha pode começar a vender aqui. Falso esconde "O que você vende?"; o texto já escrito continua legível.
# - `entry`: quem vai responder o Direct depois do toque ({ action, name }, ComoEntra). A tela manda de volta o que mostrou.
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
      entry: (entrada if disponivel?), attendant: atendente }
  end

  private

  def disponivel?
    return @disponivel if defined?(@disponivel)

    @disponivel = @pode_mudar && VENDA::Ativa.pode_oferecer_a_venda?(inbox: @inbox, account_user: @account_user)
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
