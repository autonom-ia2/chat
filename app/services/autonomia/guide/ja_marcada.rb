# A pessoa confirmou uma campanha que ainda não saiu, e o Guia propõe criar a mesma com outra hora ou outro texto (#4085).
# Quase sempre ela está mudando a que existe, e criar de novo mandaria duas vezes para o cliente. O modelo fica sabendo qual é
# ela e decide: muda a que existe, ou propõe de novo se a pessoa quer as duas. Uma vez por campanha em cada turno.
class Autonomia::Guide::JaMarcada
  def initialize(account, user)
    @account = account
    @user = user
    @avisadas = []
  end

  # `nova`: a proposta, com a descrição. -> [{ id:, nome:, hora:, remarca: }], ou vazio quando não há o que avisar.
  def avisar(nova)
    marcadas = da_mesma(nova).map(&:last).uniq - @avisadas
    @avisadas += marcadas
    marcadas.map { |uma| descrever(uma) }
  end

  # O Guia já sabia destas quando propôs de novo: a pessoa quer as duas. -> os pedidos dos cartões delas, para a nova não chegar
  # parada por causa deles (`OutrasConversas#ja_confirmada`).
  def as_duas(nova) = da_mesma(nova).select { |_, campanha| @avisadas.include?(campanha) }.map { |turno, _| turno.pedido_id }

  private

  # -> [[o cartão confirmado, a campanha dele na conta]]. A que já existe é a do registro: agendar de novo não cria outra.
  def da_mesma(nova)
    nova = nova.with_indifferent_access
    pedida = identidade.de(nova)
    return [] if pedida.nil? || pedida.marca['id']

    por_sair(pedida).reject { |turno, campanha| nada_mudou?(turno, campanha, nova) }
  end

  def por_sair(pedida)
    parecidos = confirmadas.select { |turno| pedida.pode_ser?(identidade.de(turno.acao)) && !acesso.esconde?(turno) }
    parecidos.map { |turno| [turno, turno.onde_esta_a_campanha.campanha] }.select { |_, campanha| ainda_vai_sair?(campanha) }
  end

  # Igual ao cartão, na hora em que a campanha está agora: ela pode ter sido remarcada depois do toque.
  def nada_mudou?(turno, campanha, nova)
    pedidos.o_pedido(turno.acao) == pedidos.o_pedido(nova) && identidade.hora(nova, pedidos.campos(nova)) == campanha.scheduled_at
  end

  def confirmadas
    ::Autonomia::Guide::Turno.where(account_id: @account.id, user_id: @user&.id, acao_estado: pedidos::CONFIRMADA)
                             .where("autonomia_guide_turns.acao ->> 'nome' IN (?)", ::Autonomia::Guide::CartaoDaCampanha::Leitura::MANDAM)
                             .order(:id)
  end

  def ainda_vai_sair?(campanha)
    return false unless campanha&.scheduled_at&.future?

    campanha.is_a?(::Campaign) ? campanha.active? : campanha.is_a?(::WhatsappApiCampaign) && campanha.scheduled?
  end

  # O `id` é o que a rota recebe: em `campaigns`, o número que a conta vê. A do WhatsApp API não tem como mudar.
  # A hora vai com o fuso, como a rota a espera: sem ele, a plataforma leria a hora nova em outro fuso.
  def descrever(campanha)
    remarca = campanha.is_a?(::Campaign)
    { id: remarca ? campanha.display_id : campanha.id, nome: campanha.title, remarca: remarca,
      hora: campanha.scheduled_at.in_time_zone(fuso).iso8601 }
  end

  def fuso = ActiveSupport::TimeZone[::Autonomia::Guide::Cabecalho.nome_do_fuso(@account).to_s] || Time.zone
  def acesso = (@acesso ||= ::Autonomia::Guide::AcessoDoTurno.de(@account, @user))
  def identidade = ::Autonomia::Guide::CartaoDaCampanha::Identidade
  def pedidos = ::Autonomia::Guide::OutrasConversas
end
