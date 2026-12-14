# A página Ligações: o histórico (`index`) e, para quem pode ouvir (#3890), as ligações em andamento (`agora`) e o pedido
# de escuta (`escuta`, Waha::Ligacoes::Escuta).
class Api::V1::Accounts::CallsController < Api::V1::Accounts::EnterpriseAccountsController
  before_action :exigir_quem_ouve, only: :escuta

  def index
    result = CallFinder.new(Current.user, Current.account, params).perform
    @calls = result[:calls]
    @calls_count = result[:count]
    @agentes_ia = agentes_ia
  end

  # Sem a chave, a faixa não aparece: `pode_ouvir` falso e nenhuma ligação. `preload`, não `includes`: o alcance filtra
  # pelas tabelas ligadas (funil), o que faria o `includes` virar `eager_load`, e o canal da caixa é polimórfico.
  def agora
    ligacoes = Waha::Ligacoes::Escuta.em_andamento(Current.account_user)
                                     .preload(:conversation, :accepted_by_agent, contact: { avatar_attachment: :blob }, inbox: :channel)
                                     .order(:started_at)
    render json: { pode_ouvir: Waha::Ligacoes::Escuta.pode?(Current.account_user), maximo: Waha::Ligacoes::Escuta::MAXIMO,
                   ligacoes: ligacoes.map { |call| Waha::Ligacoes::Escuta.dados(call) } }
  end

  # Ligação de caixa ou de conversa que a pessoa não vê: 404, como a que não existe.
  def escuta
    call = Waha::Ligacoes::Escuta.alcance(Current.account_user).find(params[:id])
    escuta = Waha::Ligacoes::Escuta.new(call: call, account_user: Current.account_user, remote_address: request.remote_ip)
    render json: escuta.pedir!, status: :created
  rescue Waha::Ligacoes::Escuta::Recusa => e
    render json: { erro: e.codigo }.merge(e.dados), status: e.status
  end

  private

  # A tela diz quem pode pôr a chave na função: os administradores da conta.
  def exigir_quem_ouve
    return if Waha::Ligacoes::Escuta.pode?(Current.account_user)

    render json: { erro: 'sem_permissao', administradores: Current.account.administrators.map(&:available_name) }, status: :forbidden
  end

  # #3606 (P4): o nome da agente de IA de cada ligação que ela atendeu, numa consulta só para a página inteira.
  def agentes_ia
    ids = @calls.filter_map { |call| call.meta.to_h[Waha::Ligacoes::Ia::Atendimento::MARCA] }.uniq
    return {} if ids.empty?

    Autonomia::Agents::Agent.where(account_id: Current.account.id, id: ids).pluck(:id, :name).to_h
  end
end
