require 'rails_helper'

RSpec.describe 'CRM AI usage API', type: :request do
  around do |example|
    previous_crm = ENV.fetch('CRM_KANBAN_ENABLED', nil)
    previous_ai = ENV.fetch('CRM_AI_ENABLED', nil)
    ENV['CRM_KANBAN_ENABLED'] = 'true'
    ENV['CRM_AI_ENABLED'] = 'true'
    travel_to(Time.zone.parse('2026-06-28 12:00:00')) { example.run }
  ensure
    previous_crm.nil? ? ENV.delete('CRM_KANBAN_ENABLED') : ENV['CRM_KANBAN_ENABLED'] = previous_crm
    previous_ai.nil? ? ENV.delete('CRM_AI_ENABLED') : ENV['CRM_AI_ENABLED'] = previous_ai
  end

  before do
    allow(Crm::Ai::ExchangeRate).to receive(:current).and_return(rate: BigDecimal('5.00'), fetched_at: Time.current.iso8601,
                                                                 rate_unavailable: false)
    allow(Crm::Ai::UsageBroadcaster).to receive(:broadcast)
  end

  it 'returns the raw builder payload wrapped in payload for administrators' do
    account, admin = create_account_and_user
    create(:crm_ai_usage_event, account: account, feature: 'email', model: 'gpt-5.4-mini', cost_estimate: 0.01)

    get "/api/v1/accounts/#{account.id}/crm/ai_usage", headers: auth_headers(admin)

    expect(response).to have_http_status(:ok)
    payload = response.parsed_body['payload']
    expect(payload.dig('totals', 'usage_count')).to eq(1)
    expect(payload.dig('spend_by_resource', 0, 'resource')).to eq('Criação de e-mail')
    expect(response.body).not_to include('gpt-5.4-mini')
    expect(response.body).not_to include('model')
  end

  it 'allows plain agents to view the report' do
    account, = create_account_and_user
    agent, = create_crm_agent(account: account)

    get "/api/v1/accounts/#{account.id}/crm/ai_usage", headers: auth_headers(agent)

    expect(response).to have_http_status(:ok)
  end

  it 'returns 404 when CRM AI is disabled' do
    account, admin = create_account_and_user
    ENV['CRM_AI_ENABLED'] = 'false'

    get "/api/v1/accounts/#{account.id}/crm/ai_usage", headers: auth_headers(admin)

    expect(response).to have_http_status(:not_found)
    expect(response.parsed_body['error']).to eq('crm.ai.disabled')
  end

  it 'exports CSV without content or model columns', :aggregate_failures do
    account, admin = create_account_and_user
    create(:crm_ai_usage_event, account: account, feature: 'copilot', model: 'gpt-5.4', input_tokens: 10, output_tokens: 5,
                                cost_estimate: 0.02)

    get "/api/v1/accounts/#{account.id}/crm/ai_usage/export",
        params: { export_format: 'csv' },
        headers: auth_headers(admin)

    expect(response).to have_http_status(:ok)
    expect(response.headers['Content-Disposition']).to include('attachment')
    expect(response.body.lines.first).to eq("Quando,Recurso,Conta,Tokens,Custo USD,Custo BRL\n")
    expect(response.body).to include('Assistente de respostas')
    expect(response.body).not_to include('model')
    expect(response.body).not_to include('gpt-5.4')
    expect(response.body).not_to include('prompt')
    expect(response.body).not_to include('response')
  end

  it 'exports the days asked for, with the time of the account' do
    account, admin = create_account_and_user
    travel_to(Time.zone.parse('2026-06-28T12:00:00Z')) do
      create(:crm_ai_usage_event, account: account, cost_estimate: 0.02, created_at: Time.zone.parse('2026-06-28T03:01:00Z'))
      create(:crm_ai_usage_event, account: account, cost_estimate: 0.01, created_at: Time.zone.parse('2026-06-28T02:59:00Z'))

      get "/api/v1/accounts/#{account.id}/crm/ai_usage/export", params: { export_format: 'csv', last_days: 1 }, headers: auth_headers(admin)
    end

    expect(CSV.parse(response.body, headers: true).pluck('Quando')).to eq(['2026-06-28T00:01:00-03:00'])
  end

  it 'says in the CSV which uses are on us, without their cost' do
    account, admin = create_account_and_user
    create(:crm_ai_usage_event, account: account, feature: 'guia', chave: 'plataforma', cost_estimate: 9.87)

    get "/api/v1/accounts/#{account.id}/crm/ai_usage/export", params: { export_format: 'csv' }, headers: auth_headers(admin)

    row = CSV.parse(response.body, headers: true).first
    expect(row.to_h).to include('Custo USD' => 'Por nossa conta', 'Custo BRL' => 'Por nossa conta')
    expect(response.body).not_to include('9.87')
  end

  it 'leaves the CSV cost empty when nobody knows who paid for an old use' do
    account, admin = create_account_and_user
    create(:crm_ai_usage_event, account: account, cost_estimate: 9.87, chave: nil)

    get "/api/v1/accounts/#{account.id}/crm/ai_usage/export", params: { export_format: 'csv' }, headers: auth_headers(admin)

    expect(CSV.parse(response.body, headers: true).first.to_h).to include('Custo USD' => nil, 'Custo BRL' => nil)
  end

  # #4085: uso sem valor fica vazio no arquivo, nunca zero, e não entra na soma nem na média.
  context 'with a paid use and an old one nobody knows who paid for' do
    let(:account_and_admin) { create_account_and_user }
    let(:account) { account_and_admin.first }

    before do
      create(:crm_ai_usage_event, account: account, cost_estimate: 0.02, chave: 'conta', created_at: 1.day.ago)
      create(:crm_ai_usage_event, account: account, cost_estimate: 9.87, chave: nil, created_at: 3.days.ago)
    end

    def exportar(formato)
      get "/api/v1/accounts/#{account.id}/crm/ai_usage/export", params: { export_format: formato },
                                                                headers: auth_headers(account_and_admin.second)
    end

    it 'leaves only the old use empty in the CSV', :aggregate_failures do
      exportar('csv')

      pago, antigo = CSV.parse(response.body, headers: true).map(&:to_h)
      expect(pago).to include('Custo USD' => '0.02', 'Custo BRL' => '0.1')
      expect(antigo).to include('Custo USD' => nil, 'Custo BRL' => nil)
      expect(response.body).not_to include('9.87')
    end

    it 'leaves the old use without a value in the JSON, and out of the total and the average', :aggregate_failures do
      exportar('json')

      body = response.parsed_body
      pago, antigo = body.dig('history', 'rows')
      expect(pago).to include('cost_usd' => 0.02, 'cost_brl' => 0.1)
      expect(antigo.values_at('cost_usd', 'cost_brl')).to eq([nil, nil])
      expect(body['time_series'].pluck('cost_usd')).to eq([nil, 0.02])
      expect(body['totals']).to include('usage_count' => 2, 'sem_valor_count' => 1, 'period_spend' => include('cost_usd' => 0.02),
                                        'average_cost' => include('cost_usd' => 0.02))
      expect(response.body).not_to include('9.87')
    end
  end

  it 'neutralizes CSV formula injection in text cells' do
    account, admin = create_account_and_user
    account.update!(name: '=cmd()')
    create(:crm_ai_usage_event, account: account, feature: 'copilot', model: 'gpt-5.4', cost_estimate: 0.02)

    get "/api/v1/accounts/#{account.id}/crm/ai_usage/export",
        params: { export_format: 'csv' },
        headers: auth_headers(admin)

    row = CSV.parse(response.body, headers: true).first

    expect(response).to have_http_status(:ok)
    expect(row['Conta']).to eq("'=cmd()")
  end

  it 'exports JSON without model or content fields' do
    account, admin = create_account_and_user
    create(:crm_ai_usage_event, account: account, feature: 'kb_revisao', model: 'gpt-5.4', cost_estimate: 0.02)

    get "/api/v1/accounts/#{account.id}/crm/ai_usage/export",
        params: { export_format: 'json' },
        headers: auth_headers(admin)

    expect(response).to have_http_status(:ok)
    expect(response.headers['Content-Disposition']).to include('attachment')
    body = response.parsed_body
    expect(body.dig('history', 'rows', 0, 'resource')).to eq('Base de conhecimento')
    expect(response.body).not_to include('model')
    expect(response.body).not_to include('gpt-5.4')
    expect(response.body).not_to include('prompt')
    expect(response.body).not_to include('response')
  end

  it 'allows CRM integration tokens with crm_view_reports to access ai usage when available' do
    skip 'Crm::IntegrationToken is EE-only in this fork' unless defined?(Crm::IntegrationToken)

    account, admin = create_account_and_user
    token = Crm::IntegrationToken.create!(account: account, created_by: admin, name: 'n8n', scopes: ['crm_view_reports'])

    get "/api/v1/accounts/#{account.id}/crm/ai_usage", headers: { api_access_token: token.access_token.token }

    expect(response).to have_http_status(:ok)
  end
end
