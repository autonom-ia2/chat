# #3211 — o que a API do agente contratado tem em comum: os três campos da tela do "Contratar" e da troca dos dados da
# corretora, mais o horário da equipe (#3505, os 7 dias no formato do `working_hours` da caixa), o jeito de atender e
# as perguntas ligadas (só eles passam pelo strong params), a recusa, 422 com o código do motivo e o campo que a tela destaca
# (R14; nil no `indisponivel`, que nenhum campo resolve), e a busca do agente das rotas `agents/:agent_id/...`.
module Autonomia::DadosDoContratado
  extend ActiveSupport::Concern

  TAMANHOS = ::Autonomia::Agents::Contratados::Contratar::CAMPOS
  CAMPOS = TAMANHOS.keys.map(&:to_sym).freeze
  CAMPOS_DO_DIA = %i[day_of_week closed_all_day open_all_day open_hour open_minutes close_hour close_minutes].freeze

  included do
    rescue_from ::Autonomia::Agents::Contratados::Contratar::Recusado, with: :render_recusa_do_contratado
  end

  private

  # Agente da conta (fora os de sistema e os apagados) e contratado; o resto é 404.
  def buscar_contratado
    @agent = agents_scope.find(params[:agent_id])
    raise ActiveRecord::RecordNotFound unless @agent.contratado?
  end

  # Sempre as três chaves (a ausente vai como nil, e a conferência do `Contratar` a recusa pelo tamanho). O horário da
  # equipe, o jeito de atender e as perguntas ligadas vão como nil quando não vieram (a troca mantém o guardado); o
  # horário ou as perguntas vindos e não sendo lista, a conferência os recusa.
  def dados_da_corretora
    permitidos = params.permit(*CAMPOS, :comportamento, horario_equipe: CAMPOS_DO_DIA, perguntas: [])
    CAMPOS.index_with { |campo| permitidos[campo] }
          .merge(horario_equipe: horario_da_equipe(permitidos), comportamento: permitidos[:comportamento],
                 perguntas: perguntas_ligadas(permitidos))
  end

  def horario_da_equipe(permitidos)
    return unless params.key?(:horario_equipe)

    horario = permitidos[:horario_equipe]
    horario.is_a?(Array) ? horario.map(&:to_h) : []
  end

  # #3505: os ids das perguntas que a corretora ligou (`Contratados::Perguntas`); `false` quando vieram fora de uma lista.
  def perguntas_ligadas(permitidos)
    return unless params.key?(:perguntas)

    permitidos[:perguntas] || false
  end

  def render_recusa_do_contratado(error)
    texto = I18n.t("autonomia.contratados.recusa.#{error.motivo}", maximo: TAMANHOS[error.motivo]&.max)
    render json: { error: texto, code: error.motivo, campo: error.campo }, status: :unprocessable_entity
  end
end
