# A chave "Atender ligações pelo painel" da caixa (#3502, aba Ligações; #3748, bloco da página WhatsApp API na caixa
# oficial com o Híbrido) e o limite de ligações feitas por dia (#3509), no WahaCallsController. Contrato:
# - GET chave {inbox_id}: `disponivel`, `motivo` (por que ainda não dá: sem_flag, hibrido_desconectado, hibrido_pausado,
#   conta_sem_motor_proprio, motor_sem_ligacoes; nil quando dá), `ligada`, `pode_mudar`, `liga`, `limite_por_dia`,
#   `feitas_hoje`. Quem vê a caixa lê; só quem gerencia as caixas muda.
# - PATCH chave {inbox_id, ligada, trocar}: a mesma resposta. 422 `not_changed` quando o motor não mudou. 409
#   `numero_ja_atendido` com a outra `caixa` {id, nome} e `pode_trocar` quando o número já atende ligações por ela (D3:
#   uma caixa por número); com `trocar: true`, a outra larga as ligações e esta liga.
# - PATCH limite {inbox_id, limite_por_dia}: nulo desliga.
module Api::V1::Accounts::Concerns::ChaveDaCaixa
  extend ActiveSupport::Concern

  MUDAR_A_CHAVE = %i[mudar_chave mudar_limite].freeze

  def chave
    render json: dados_da_chave(pode_mudar: policy(@inbox).update?)
  end

  def mudar_limite
    valor = params[:limite_por_dia].presence&.to_i
    Waha::Ligacoes::Limite.new(@inbox).mudar!(valor)
    render json: dados_da_chave(pode_mudar: true)
  end

  def mudar_chave
    chave_da_caixa.mudar!(ActiveModel::Type::Boolean.new.cast(params[:ligada]) == true, trocar: trocar_se)
    render json: dados_da_chave(pode_mudar: true)
  rescue Waha::Ligacoes::Chave::NumeroJaAtendido => e
    render json: { error: 'numero_ja_atendido', caixa: { id: e.caixa.id, nome: e.caixa.name }, pode_trocar: policy(e.caixa).update? },
           status: :conflict
  rescue Waha::Ligacoes::Chave::Recusada => e
    Rails.logger.warn("[waha calls] chave da caixa #{@inbox.id} recusada: #{e.message}")
    render json: { error: 'not_changed' }, status: :unprocessable_entity
  end

  private

  # Troca só quem pediu a troca e também gerencia a outra caixa.
  def trocar_se
    trocar = ActiveModel::Type::Boolean.new.cast(params[:trocar]) == true
    ->(outra) { trocar && policy(outra).update? }
  end

  def dados_da_chave(pode_mudar:)
    limite = Waha::Ligacoes::Limite.new(@inbox)
    { disponivel: chave_da_caixa.disponivel?, motivo: chave_da_caixa.motivo, ligada: chave_da_caixa.ligada?, pode_mudar: pode_mudar,
      liga: Waha::Ligacoes::Motor.new(@inbox).liga?, limite_por_dia: limite.por_dia, feitas_hoje: limite.feitas_hoje }
  end

  def chave_da_caixa
    @chave_da_caixa ||= Waha::Ligacoes::Chave.new(@inbox)
  end
end
