# A porta do Agente de Cotação (PRD §18-19).
#
# Herda o gate do módulo: feature ligada + conta marcada + `insurance_view` para ler e `insurance_manage` para criar e
# alterar. Um agente que fala com cliente e carrega credencial de portal não se cria por acidente.
#
# #3518 — o corpo: `quote_agent { name, broker_name, about_broker, behavior, team_hours }`. `team_hours` são os 7
# dias da equipe no formato do `working_hours` da caixa (`HorarioDaEquipe`); `business_hours` (o horário em texto) só
# na criação, para quem ainda manda o formulário antigo; na alteração ele é recusado (422), para a troca não responder
# 200 sem mudar nada. Na alteração, o que não veio fica como está guardado.
class Api::V1::Accounts::Autonomia::Insurance::QuoteAgentController <
  Api::V1::Accounts::Autonomia::Insurance::BaseController
  CAMPOS_DO_DIA = ::Autonomia::DadosDoContratado::CAMPOS_DO_DIA

  rescue_from ::Autonomia::Insurance::QuoteAgent::Builder::EscolhaInvalidaError, with: :render_recusa

  # GET — existe? A tela decide entre oferecer "criar" e oferecer "abrir".
  def show
    @agent = agente_existente
    render :show
  end

  # POST — cria pronto: principal, especialista de auto e as instruções com nome, horário e
  # comportamento já substituídos.
  def create
    @agent = ::Autonomia::Insurance::QuoteAgent::Builder.new(account: Current.account, **dados, horario: dados_do_corpo[:business_hours]).call
    render :show, status: :created
  rescue ::Autonomia::Insurance::QuoteAgent::Builder::JaExiste
    # Não é erro do usuário nem falha: alguém clicou duas vezes, ou já havia um. A tela mostra o que
    # existe em vez de uma mensagem de erro sobre algo que ela mesma pediu.
    @agent = agente_existente
    render :show, status: :conflict
  rescue ::Autonomia::Insurance::QuoteAgent::Builder::SlugDesconhecido => e
    # NÃO É ERRO DE QUEM CLICOU, e por isso não é 422: é a nossa constante de ferramentas apontando
    # para um slug que não existe no catálogo. Quem preencheu o formulário não tem como consertar, e
    # devolver a mensagem crua entregaria o catálogo interno de ferramentas ao cliente da API. O
    # detalhe fica no log, para quem vai corrigir a constante; o cliente recebe um código estável e
    # a tela cai no erro genérico que ela já sabe mostrar.
    Rails.logger.error("[autonomia][quote_agent] slug fora do catálogo: #{e.message}")
    render json: { error: 'configuracao_invalida' }, status: :internal_server_error
  end

  # PATCH — #3518: troca as escolhas da Lia que já existe (`QuoteAgent::DadosDaCorretora`). Sem Lia na conta, 404.
  def update
    agente = agente_existente
    raise ActiveRecord::RecordNotFound if agente.nil?

    recusar_horario_em_texto!
    @agent = ::Autonomia::Insurance::QuoteAgent::DadosDaCorretora.new(agent: agente, **dados).call
    render :show
  end

  private

  def agente_existente
    ::Autonomia::Agents::Agent.kept.find_by(account: Current.account, agent_type: 'insurance_quote')
  end

  def dados_do_corpo
    @dados_do_corpo ||= params.require(:quote_agent).permit(:name, :broker_name, :about_broker, :business_hours, :behavior,
                                                            team_hours: CAMPOS_DO_DIA)
  end

  # Os campos que vieram (nil = não veio). `team_hours` vazio continua sendo um horário, e a conferência o recusa.
  def dados
    corpo = dados_do_corpo
    { nome_agente: corpo[:name], nome_corretora: corpo[:broker_name], sobre_corretora: corpo[:about_broker],
      comportamento: corpo[:behavior], horario_equipe: dias_da_equipe(corpo) }
  end

  def recusar_horario_em_texto!
    return unless dados_do_corpo.key?(:business_hours)

    raise ::Autonomia::Insurance::QuoteAgent::Builder::HorarioInvalido.new(
      'business_hours só vale na criação; na alteração, o horário vai em team_hours', campo: 'horario_equipe'
    )
  end

  # `team_hours` que veio fora do formato (texto, um dia solto) o strong params descarta, e pareceria "não veio": a
  # troca responderia 200 sem mudar nada. Vira lista vazia, que a conferência recusa (como no agente contratado).
  def dias_da_equipe(corpo)
    return unless params[:quote_agent].respond_to?(:key?) && params[:quote_agent].key?(:team_hours)

    dias = corpo[:team_hours]
    dias.is_a?(Array) ? dias.map(&:to_h) : []
  end

  # As escolhas da corretora: `error` é a classe, `code` o que a tela traduz (#3518: o vocabulário da recusa do agente
  # contratado, `erroDoContratado`), `campo` o campo da tela (para ela marcar e focar) e `detail` o motivo — o campo e
  # por quê, nunca o valor digitado (o `detail` serve ao log).
  def render_recusa(error)
    render json: { error: error.class.name.demodulize.underscore, code: error.codigo, campo: error.campo, detail: error.message },
           status: :unprocessable_entity
  end
end
