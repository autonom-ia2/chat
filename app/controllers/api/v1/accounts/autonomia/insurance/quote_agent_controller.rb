# A porta do Agente de Cotação (PRD §18-19).
#
# Herda o gate do módulo: feature ligada + conta marcada + `insurance_view` para ler e `insurance_manage` para criar e
# alterar. Um agente que fala com cliente e carrega credencial de portal não se cria por acidente.
#
# #3518 — o corpo: `quote_agent { name, broker_name, about_broker, behavior, team_hours }`. `team_hours` são os 7
# dias da equipe no formato do `working_hours` da caixa (`HorarioDaEquipe`); `business_hours` (o horário em texto) só
# na criação, para quem ainda manda o formulário antigo; na alteração ele é recusado (422), para a troca não responder
# 200 sem mudar nada. Na alteração, o que não veio fica como está guardado.
# #3504 PR 4 — `questions { auto: [ids] }`: as perguntas que a corretora liga, além do mínimo (`QuoteAgent::Perguntas`),
# só na alteração. Sem os dados da corretora no corpo, só as perguntas mudam.
class Api::V1::Accounts::Autonomia::Insurance::QuoteAgentController <
  Api::V1::Accounts::Autonomia::Insurance::BaseController
  CAMPOS_DO_DIA = ::Autonomia::DadosDoContratado::CAMPOS_DO_DIA

  rescue_from ::Autonomia::Insurance::QuoteAgent::Builder::EscolhaInvalidaError, with: :render_recusa
  # #3574: sem o corpo `quote_agent`, a recusa diz o que falta (`code` e `campo`), como as outras desta porta.
  around_action :recusar_sem_corpo, only: %i[create update]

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
    # As perguntas recusadas não podem deixar os dados da corretora gravados pela metade: conferidas antes de tudo.
    novas = ::Autonomia::Insurance::QuoteAgent::Perguntas.conferir_todas!(perguntas) if params[:quote_agent].key?(:questions)
    @agent = agente
    # Numa transação só: se a troca das perguntas falhar ao gravar, os dados da corretora também voltam.
    agente.with_lock do
      @agent = ::Autonomia::Insurance::QuoteAgent::DadosDaCorretora.new(agent: agente, **dados).call if dados.values.any? { |valor| !valor.nil? }
      @agent = ::Autonomia::Insurance::QuoteAgent::Perguntas.trocar!(agente, novas) if novas
    end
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

  # `{ 'auto' => [ids] }`. Sem strong params de propósito: tudo que vem é conferido contra o catálogo
  # (`Perguntas.conferir!`), e o que o permit descartaria em silêncio (um texto no lugar da lista) volta como recusa.
  def perguntas
    bruto = params[:quote_agent][:questions]
    bruto.respond_to?(:to_unsafe_h) ? bruto.to_unsafe_h : bruto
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

  # O `require(:quote_agent)` fica: é por ele que o Guia sabe que os campos vão dentro de `quote_agent` (#900). Um
  # `rescue_from` não serve: o `handle_with_exception` (around_action do ApplicationController, por fora deste) pega o
  # ParameterMissing antes e responde só a mensagem crua, sem `code` nem `campo`.
  def recusar_sem_corpo
    yield
  rescue ActionController::ParameterMissing
    render json: { error: 'corpo_ausente', code: 'quote_agent', campo: 'quote_agent', detail: 'falta o corpo quote_agent' },
           status: :unprocessable_entity
  end
end
