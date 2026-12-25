require 'rails_helper'

RSpec.describe Crm::Reports::AiUsage do
  around do |example|
    travel_to(Time.zone.parse('2026-06-28 12:00:00')) { example.run }
  end

  before do
    allow(Crm::Ai::ExchangeRate).to receive(:current).and_return(rate: BigDecimal('5.50'), fetched_at: Time.current.iso8601,
                                                                 rate_unavailable: false)
    allow(Crm::Ai::UsageBroadcaster).to receive(:broadcast)
  end

  def payload(account:, params: {})
    described_class.new(account: account, com_valores: true,
                        params: params.reverse_merge(since: 1.week.ago.iso8601, until: Time.current.iso8601)).perform
  end

  it 'returns top aggregates, decimal BRL conversion and cache savings percentage' do
    account = create(:account)
    create(:crm_ai_usage_event, account: account, model: 'gpt-5.4-mini', input_tokens: 1000, cached_tokens: 100,
                                output_tokens: 200, cost_estimate: 0.001575)
    create(:crm_ai_usage_event, account: account, model: 'gpt-5.4', input_tokens: 2000, cached_tokens: 500,
                                output_tokens: 100, cost_estimate: 0.005375)

    result = payload(account: account)

    expect(result.dig(:totals, :usage_count)).to eq(2)
    expect(result.dig(:totals, :period_spend, :cost_usd)).to be_within(0.000001).of(0.00695)
    expect(result.dig(:totals, :period_spend, :cost_brl)).to be_within(0.000001).of(0.038225)
    expect(result.dig(:totals, :average_cost, :cost_usd)).to be_within(0.000001).of(0.003475)

    # (100 * (0.75 - 0.075) + 500 * (2.5 - 0.25)) / 1_000_000 = 0.0011925
    expect(result.dig(:totals, :cache_savings, :cost_usd)).to be_within(0.000001).of(0.001193)
    expect(result.dig(:totals, :cache_savings_pct)).to be_within(0.01).of(14.64)
  end

  it 'reports cache savings net of the cache write premium on the 5.6 family' do
    account = create(:account)
    create(:crm_ai_usage_event, account: account, model: 'gpt-5.6-luna', input_tokens: 2000,
                                cached_tokens: 1000, cache_write_tokens: 800, output_tokens: 100,
                                cost_estimate: 0.01)

    result = payload(account: account)

    expect(result.dig(:totals, :period_spend, :cost_usd)).to eq(0.01) # custo histórico persistido permanece

    # leitura: 1000 * (0.2 - 0.02) = 180 ; escrita: 800 * (0.25 - 0.2) = 40
    # líquido = (180 - 40) / 1_000_000 = 0.00014
    expect(result.dig(:totals, :cache_savings, :cost_usd)).to be_within(0.000001).of(0.00014)
  end

  it 'keeps cache savings untouched for models without a cache write rate' do
    account = create(:account)
    create(:crm_ai_usage_event, account: account, model: 'gpt-5.4', input_tokens: 2000,
                                cached_tokens: 500, cache_write_tokens: 900, output_tokens: 100,
                                cost_estimate: 0.01)

    result = payload(account: account)

    # gpt-5.4 não cobra cache write -> sobretaxa zero, só o desconto de leitura
    # 500 * (2.5 - 0.25) / 1_000_000 = 0.001125
    expect(result.dig(:totals, :cache_savings, :cost_usd)).to be_within(0.000001).of(0.001125)
  end

  it 'groups real feature strings into humanized resources and keeps unknown features as Outros' do
    account = create(:account)
    create(:crm_ai_usage_event, account: account, feature: 'resumo', cost_estimate: 0.01)
    create(:crm_ai_usage_event, account: account, feature: 'resumo_reuniao', cost_estimate: 0.02)
    create(:crm_ai_usage_event, account: account, feature: 'kb_instrucao', cost_estimate: 0.03)
    create(:crm_ai_usage_event, account: account, feature: 'feature_nova', cost_estimate: 0.04)

    resources = payload(account: account)[:spend_by_resource].index_by { |row| row[:resource] }

    expect(resources['Resumos'][:usage_count]).to eq(2)
    expect(resources['Resumos'][:cost_usd]).to be_within(0.000001).of(0.03)
    expect(resources['Base de conhecimento'][:usage_count]).to eq(1)
    expect(resources['Outros'][:usage_count]).to eq(1)
  end

  # #1367: o Construtor passou a medir por fase e o Testar ganhou rótulo próprio. Para quem lê a tela nada
  # muda: as fases somam no mesmo recurso do rótulo antigo, e o Testar continua onde sempre esteve.
  it 'keeps the builder phases and the agent test under the resources they were counted before' do
    account = create(:account)
    %w[agente_builder agente_builder_coleta agente_builder_fechamento agente_builder_ajuste agente_builder_conferencia].each do |feature|
      create(:crm_ai_usage_event, account: account, feature: feature, cost_estimate: 0.01)
    end
    %w[agente_teste agente_prova_do_ajuste].each do |feature|
      create(:crm_ai_usage_event, account: account, feature: feature, cost_estimate: 0.01)
    end

    resources = payload(account: account)[:spend_by_resource].index_by { |row| row[:resource] }

    expect(resources['Construtor de agente'][:usage_count]).to eq(5)
    expect(resources['Assistente de respostas'][:usage_count]).to eq(2)
    expect(resources).not_to have_key('Outros')
  end

  it 'scopes data to account, since/until and optional pipeline without defaulting to a pipeline' do
    account = create(:account)
    other_account = create(:account)
    admin = create(:user, account: account, role: :administrator)
    pipeline, = create_crm_pipeline(account: account, user: admin)
    other_pipeline, = create_crm_pipeline(account: account, user: admin, name: 'Outro funil')

    create(:crm_ai_usage_event, account: account, pipeline_id: pipeline.id, cost_estimate: 0.01, created_at: 1.day.ago)
    create(:crm_ai_usage_event, account: account, pipeline_id: nil, cost_estimate: 0.02, created_at: 1.day.ago)
    create(:crm_ai_usage_event, account: account, pipeline_id: other_pipeline.id, cost_estimate: 0.03, created_at: 1.day.ago)
    create(:crm_ai_usage_event, account: other_account, cost_estimate: 0.04, created_at: 1.day.ago)
    create(:crm_ai_usage_event, account: account, cost_estimate: 0.05, created_at: 10.days.ago)

    all_pipelines = payload(account: account)
    only_pipeline = payload(account: account, params: { pipeline_id: pipeline.id, since: 1.week.ago.iso8601, until: Time.current.iso8601 })

    expect(all_pipelines.dig(:totals, :usage_count)).to eq(3)
    expect(all_pipelines.dig(:totals, :period_spend, :cost_usd)).to be_within(0.000001).of(0.06)
    expect(only_pipeline.dig(:totals, :usage_count)).to eq(1)
    expect(only_pipeline.dig(:totals, :period_spend, :cost_usd)).to be_within(0.000001).of(0.01)
  end

  # #4085: o que roda na nossa chave não é gasto da conta. Conta como uso e fica à parte, sem valor.
  it 'leaves what runs on our key out of the money and counts it apart', :aggregate_failures do
    account = create(:account)
    create(:crm_ai_usage_event, account: account, feature: 'guia_tarefa', cost_estimate: 0.02, chave: 'conta')
    create(:crm_ai_usage_event, account: account, feature: 'guia', cost_estimate: 5, cached_tokens: 900, chave: 'plataforma')
    create(:crm_ai_usage_event, account: account, feature: 'jev_guia', model: 'jev-1.13.0', cost_estimate: 7, chave: nil)

    result = payload(account: account)

    expect(result[:por_nossa_conta]).to eq(usage_count: 2)
    expect(result[:totals]).to include(usage_count: 3, cache_savings: include(cost_usd: 0.0))
    expect(result.dig(:totals, :period_spend, :cost_usd)).to eq(0.02)
    expect(result.dig(:totals, :average_cost, :cost_usd)).to eq(0.02)
    expect(result[:spend_by_resource].pluck(:resource, :usage_count)).to eq([['Guia da Plataforma', 1]])
    expect(result[:time_series]).to contain_exactly(include(usage_count: 3, cost_usd: 0.02))
    nossos, pagos = result.dig(:history, :rows).partition { |row| row[:por_nossa_conta] }
    expect(nossos.size).to eq(2)
    expect(nossos.flat_map(&:keys)).not_to include(:cost_usd, :cost_brl)
    expect(pagos.first[:cost_usd]).to eq(0.02)
  end

  # #4085: gravado antes da coluna. Depois da chave que a conta tem hoje, foi ela; antes, não dá para saber.
  it 'counts an old use nobody knows who paid for, without money and without saying who paid', :aggregate_failures do
    account = create(:account)
    allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
    create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account, settings: { 'api_key' => 'chave-de-teste' },
                               created_at: 2.days.ago)
    create(:crm_ai_usage_event, account: account, cost_estimate: 0.02, chave: nil, created_at: 1.day.ago)
    create(:crm_ai_usage_event, account: account, cost_estimate: 5, chave: nil, created_at: 4.days.ago)

    result = payload(account: account)

    expect(result[:por_nossa_conta]).to eq(usage_count: 0)
    expect(result[:totals]).to include(usage_count: 2, paid_count: 1, sem_valor_count: 1, period_spend: include(cost_usd: 0.02),
                                       average_cost: include(cost_usd: 0.02))
    pago, antigo = result.dig(:history, :rows)
    expect(pago[:cost_usd]).to eq(0.02)
    expect(antigo.keys).not_to include(:cost_usd, :cost_brl, :por_nossa_conta)
    expect(result[:time_series].map { |ponto| ponto[:cost_usd] }).to eq([nil, 0.02])
    expect(result[:spend_by_resource].sum { |linha| linha[:usage_count] }).to eq(1)
  end

  it 'gives the uses, and no money, when nobody knows who paid for any of them', :aggregate_failures do
    account = create(:account)
    create(:crm_ai_usage_event, account: account, cost_estimate: 5, chave: nil)
    create(:crm_ai_usage_event, account: account, cost_estimate: 5, chave: 'plataforma')

    result = payload(account: account)

    expect(result).to include(com_valores: true, totals: { usage_count: 2 }, por_nossa_conta: { usage_count: 1 })
    expect(result[:spend_by_resource].pluck(:usage_count)).to eq([1])
    expect(result.to_json).not_to include('cost_usd')
  end

  it 'a failed call without a mark does not hide the zero spend of who uses our key' do
    account = create(:account)
    create(:crm_ai_usage_event, account: account, chave: 'plataforma')
    create(:crm_ai_usage_event, account: account, chave: nil, cost_estimate: 0)

    expect(payload(account: account).dig(:totals, :period_spend, :cost_usd)).to eq(0.0)
  end

  it 'builds a time series by the selected group_by' do
    account = create(:account)
    create(:crm_ai_usage_event, account: account, cost_estimate: 0.01, created_at: Time.zone.parse('2026-06-28 10:05:00'))
    create(:crm_ai_usage_event, account: account, cost_estimate: 0.02, created_at: Time.zone.parse('2026-06-28 10:45:00'))
    create(:crm_ai_usage_event, account: account, cost_estimate: 0.03, created_at: Time.zone.parse('2026-06-28 11:05:00'))

    series = payload(account: account, params: { group_by: 'hour', since: Time.zone.parse('2026-06-28').iso8601,
                                                 until: Time.current.iso8601 })[:time_series]

    expect(series.map { |point| point[:timestamp] }).to eq(['2026-06-28T10:00:00Z', '2026-06-28T11:00:00Z'])
    expect(series.first[:cost_usd]).to be_within(0.000001).of(0.03)
    expect(series.second[:cost_usd]).to be_within(0.000001).of(0.03)
  end

  # #4231: cada gasto no dia em que aconteceu, no relógio da conta, em todos os períodos.
  describe 'the day of the account' do
    def uso(account, custo, quando)
      create(:crm_ai_usage_event, account: account, cost_estimate: custo, chave: 'conta', created_at: Time.zone.parse(quando))
    end

    def relatorio(account, last_days, group_by = 'day')
      described_class.new(account: account, com_valores: true, params: { last_days: last_days, group_by: group_by }).perform
    end

    def dias(resultado)
      resultado[:time_series].reject { |ponto| ponto[:usage_count].zero? }.to_h { |ponto| [ponto[:timestamp], ponto[:cost_usd]] }
    end

    it 'keeps the uses around midnight in Brasília each in its own day', :aggregate_failures do
      account = create(:account)
      uso(account, 0.01, '2026-06-28T02:59:00Z') # 27/06 às 23:59
      uso(account, 0.02, '2026-06-28T03:01:00Z') # 28/06 às 00:01

      hoje = relatorio(account, 1, 'hour')
      semana = relatorio(account, 7)

      expect(hoje[:period]).to include(since: '2026-06-28T00:00:00-03:00', timezone: 'America/Sao_Paulo')
      expect(hoje.dig(:totals, :period_spend, :cost_usd)).to eq(0.02)
      expect(dias(hoje)).to eq('2026-06-28T03:00:00Z' => 0.02)
      expect(dias(semana)).to eq('2026-06-27T03:00:00Z' => 0.01, '2026-06-28T03:00:00Z' => 0.02)
      expect(semana.dig(:history, :rows).pluck(:created_at)).to eq(%w[2026-06-28T00:01:00-03:00 2026-06-27T23:59:00-03:00])
    end

    it 'cuts the day in the time zone of an account elsewhere', :aggregate_failures do
      account = create(:account, reporting_timezone: 'Asia/Tokyo')
      uso(account, 0.01, '2026-06-27T14:59:00Z') # 27/06 às 23:59
      uso(account, 0.02, '2026-06-27T15:01:00Z') # 28/06 às 00:01

      expect(dias(relatorio(account, 7))).to eq('2026-06-26T15:00:00Z' => 0.01, '2026-06-27T15:00:00Z' => 0.02)
      expect(relatorio(account, 1)).to include(period: include(since: '2026-06-28T00:00:00+09:00', timezone: 'Asia/Tokyo'),
                                               totals: include(usage_count: 1))
    end

    # Hoje, Semana e Mês: a primeira barra é o começo do período, e a última é a de agora, tudo no mesmo fuso.
    [['America/Sao_Paulo', '2026-06-28', '-03:00'], ['Asia/Tokyo', '2026-06-28', '+09:00'],
     ['Pacific/Auckland', '2026-06-29', '+12:00']].each do |fuso, hoje, diferenca|
      it "starts and ends every period in the same time zone as the bars in #{fuso}", :aggregate_failures do
        account = create(:account, reporting_timezone: fuso)
        periodos = { 1 => 'hour', 7 => 'day', 30 => 'day' }

        periodos.each do |last_days, group_by|
          resultado = relatorio(account, last_days, group_by)
          periodo = resultado[:period]
          comeco = "#{Date.parse(hoje) - (last_days - 1)}T00:00:00#{diferenca}"
          barras = resultado[:time_series].map { |ponto| Time.zone.parse(ponto[:timestamp]) }

          expect(periodo).to include(since: comeco, until: Time.current.in_time_zone(fuso).iso8601, timezone: fuso)
          expect(barras.first).to eq(Time.zone.parse(comeco))
          expect(barras.last).to eq(Time.current.in_time_zone(fuso).public_send("beginning_of_#{group_by}"))
        end
      end
    end

    it 'shows the days and the hours without any use as zero', :aggregate_failures do
      account = create(:account)
      uso(account, 0.01, '2026-06-26T15:00:00Z')

      semana = relatorio(account, 7)[:time_series]
      expect(semana.pluck(:timestamp)).to eq((22..28).map { |dia| "2026-06-#{dia}T03:00:00Z" })
      expect(semana.pluck(:cost_usd)).to eq([0, 0, 0, 0, 0.01, 0, 0])
      # São 9h em Brasília: da meia-noite até agora, sem as horas que ainda não vieram.
      hoje = relatorio(account, 1, 'hour')[:time_series]
      expect(hoje.pluck(:usage_count)).to eq([0] * 10)
      expect(hoje.last[:timestamp]).to eq('2026-06-28T12:00:00Z')
    end

    it 'starts at midnight even when today has none, as when the clock moves forward in Santiago' do
      account = create(:account, reporting_timezone: 'America/Santiago')
      travel_to(Time.zone.parse('2026-09-06T15:00:00Z')) do
        expect(relatorio(account, 7)[:period][:since]).to eq('2026-08-31T00:00:00-04:00')
      end
    end

    it 'gives whole days, so the same day costs the same in the week and in the month', :aggregate_failures do
      account = create(:account)
      uso(account, 0.01, '2026-06-22T03:00:00Z') # 22/06 às 00:00, o primeiro da semana
      uso(account, 0.02, '2026-06-22T20:00:00Z')
      uso(account, 0.04, '2026-06-22T02:59:00Z') # 21/06

      expect(dias(relatorio(account, 7))).to eq('2026-06-22T03:00:00Z' => 0.03)
      expect(dias(relatorio(account, 30))).to eq('2026-06-21T03:00:00Z' => 0.04, '2026-06-22T03:00:00Z' => 0.03)
    end
  end

  it 'paginates history and never serializes model' do
    account = create(:account)
    create_list(:crm_ai_usage_event, 30, account: account, model: 'gpt-5.4', cost_estimate: 0.01)

    result = payload(account: account, params: { page: 2 })
    serialized = result.to_json

    expect(result.dig(:history, :page)).to eq(2)
    expect(result.dig(:history, :per_page)).to eq(25)
    expect(result.dig(:history, :total_count)).to eq(30)
    expect(result.dig(:history, :rows).size).to eq(5)
    expect(serialized).not_to include('model')
    expect(serialized).not_to include('prompt')
    expect(serialized).not_to include('response')
  end

  it 'floors the window at CRM_AI_USAGE_BASELINE_AT, hiding pre-baseline events without deleting them' do
    account = create(:account)
    create(:crm_ai_usage_event, account: account, cost_estimate: 0.01, created_at: Time.zone.parse('2026-06-27 09:00:00'))
    create(:crm_ai_usage_event, account: account, cost_estimate: 0.02, created_at: Time.zone.parse('2026-06-28 09:00:00'))

    with_modified_env CRM_AI_USAGE_BASELINE_AT: '2026-06-28 00:00:00' do
      result = payload(account: account)

      expect(result.dig(:totals, :usage_count)).to eq(1)
      expect(result.dig(:totals, :period_spend, :cost_usd)).to be_within(0.000001).of(0.02)
      expect(result.dig(:period, :since)).to eq(Time.zone.parse('2026-06-28 00:00:00').iso8601)
    end
  end

  it 'ignores the baseline when the ENV is unset (no regression)' do
    account = create(:account)
    create(:crm_ai_usage_event, account: account, cost_estimate: 0.01, created_at: Time.zone.parse('2026-06-27 09:00:00'))
    create(:crm_ai_usage_event, account: account, cost_estimate: 0.02, created_at: Time.zone.parse('2026-06-28 09:00:00'))

    expect(payload(account: account).dig(:totals, :usage_count)).to eq(2)
  end

  it 'marks BRL values unavailable when no exchange rate is available' do
    allow(Crm::Ai::ExchangeRate).to receive(:current).and_return(rate: nil, rate_unavailable: true)
    account = create(:account)
    create(:crm_ai_usage_event, account: account, cost_estimate: 0.01)

    result = payload(account: account)

    expect(result.dig(:exchange_rate, :rate_unavailable)).to be(true)
    expect(result.dig(:totals, :period_spend, :cost_usd)).to eq(0.01)
    expect(result.dig(:totals, :period_spend, :cost_brl)).to be_nil
    expect(result.dig(:totals, :period_spend, :rate_unavailable)).to be(true)
  end
end
