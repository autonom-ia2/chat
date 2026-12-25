require 'csv'

class Api::V1::Accounts::Crm::AiUsageController < Api::V1::Accounts::Crm::BaseController
  before_action :ensure_crm_ai_enabled
  before_action :authorize_reports
  before_action :ensure_visible_pipeline

  def index
    render json: { payload: builder.perform }
  end

  def export
    payload = builder.perform
    # `:format` is forced to json by the API routes, so the export type comes in a
    # dedicated `export_format` query param (defaults to CSV).
    report_format = params[:export_format].to_s == 'json' ? 'json' : 'csv'

    return export_json(payload) if report_format == 'json'

    export_csv(payload)
  end

  private

  def authorize_reports
    authorize %i[crm report], :view?
  end

  # Acesso por funil (#1148, PR D): sem funil, o consumo é o da conta inteira (custo, não número de funil); filtrar por
  # um funil que a pessoa não tem no painel é 404, como nos relatórios.
  def ensure_visible_pipeline
    return if params[:pipeline_id].blank?

    visible = Crm::Access::VisiblePipelines.new(user: Current.user, account: Current.account, account_user: Current.account_user)
    visible.apply_to_reports(Current.account.crm_pipelines).find(params[:pipeline_id]) if visible.restricted?
  end

  def builder
    ::Crm::Reports::AiUsage.new(account: Current.account, params: report_params, com_valores: com_valores?)
  end

  # Values in money are the account's costs: administrator or financial_view (#1969). Who only sees CRM reports gets
  # counts and tokens.
  def com_valores?
    Current.account_user&.permission_granted?('financial_view') || false
  end

  def export_json(payload)
    send_data payload.to_json,
              filename: export_filename('json'),
              type: 'application/json; charset=utf-8',
              disposition: 'attachment'
  end

  def export_csv(payload)
    send_data csv_for(payload),
              filename: export_filename('csv'),
              type: 'text/csv; charset=utf-8',
              disposition: 'attachment'
  end

  def csv_for(payload)
    valores = payload[:com_valores]
    CSV.generate do |csv|
      csv << (%w[Quando Recurso Conta Tokens] + (valores ? ['Custo USD', 'Custo BRL'] : []))
      payload.dig(:history, :rows).to_a.each do |row|
        linha = [row[:created_at], csv_safe(row[:resource]), csv_safe(row.dig(:account, :name)), row[:total_tokens]]
        csv << (valores ? linha + custo_no_csv(row) : linha)
      end
    end
  end

  def custo_no_csv(row)
    row[:por_nossa_conta] ? ['Por nossa conta', 'Por nossa conta'] : [row[:cost_usd], row[:cost_brl]]
  end

  def csv_safe(value)
    string = value.to_s
    return string unless string.start_with?('=', '+', '-', '@', "\t", "\r")

    "'#{string}"
  end

  def export_filename(extension)
    "crm_ai_usage_#{Time.current.strftime('%Y%m%d%H%M%S')}.#{extension}"
  end

  def report_params
    params.permit(:since, :until, :last_days, :group_by, :pipeline_id, :page, :format)
  end
end
