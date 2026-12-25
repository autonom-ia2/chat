import { flushPromises, mount } from '@vue/test-utils';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import CrmAiUsageAPI from 'dashboard/api/crmAiUsage';
import CrmKanbanAPI from 'dashboard/api/crmKanban';
import { withFullI18n } from 'test-i18n';
import CrmAiUsagePage from './CrmAiUsagePage.vue';

// The global setup registers an empty i18n instance; this spec asserts on
// translated copy, so load the real messages (see vitest.setup.js).
withFullI18n();

const emitterHandlers = {};

vi.mock('dashboard/api/crmAiUsage', () => ({
  default: {
    get: vi.fn(),
    export: vi.fn(),
  },
}));

vi.mock('dashboard/api/crmKanban', () => ({
  default: { getReportAiVsHuman: vi.fn() },
}));

vi.mock('dashboard/composables/emitter', () => ({
  useEmitter: vi.fn((event, handler) => {
    emitterHandlers[event] = handler;
  }),
}));

vi.mock('shared/components/charts/BarChart.vue', () => ({
  default: {
    name: 'BarChart',
    props: {
      data: {
        type: Object,
        default: () => ({}),
      },
    },
    template:
      '<div data-test-id="bar-chart">{{ data.categories.join(",") }}</div>',
  },
}));

const makePayload = (overrides = {}) => ({
  account: { id: 85, name: 'Autonom.ia' },
  com_valores: true,
  period: {
    since: '2026-06-22T00:00:00-03:00',
    until: '2026-06-28T09:00:00-03:00',
    group_by: 'day',
    timezone: 'America/Sao_Paulo',
  },
  exchange_rate: {
    pair: 'USD-BRL',
    rate: 5.5,
    fetched_at: '2026-06-28T11:00:00Z',
    rate_unavailable: false,
  },
  totals: {
    usage_count: 2,
    paid_count: 2,
    period_spend: { cost_usd: 22.445455, cost_brl: 123.45 },
    average_cost: { cost_usd: 11.222727, cost_brl: 61.725 },
    cache_savings: { cost_usd: 1, cost_brl: 5.5 },
    cache_savings_pct: 4.27,
  },
  spend_by_resource: [
    {
      resource: 'Assistente de respostas',
      usage_count: 1,
      input_tokens: 100,
      cached_tokens: 20,
      output_tokens: 30,
      cost_usd: 10,
      cost_brl: 55,
    },
    {
      resource: 'Base de conhecimento',
      usage_count: 1,
      input_tokens: 50,
      cached_tokens: 5,
      output_tokens: 20,
      cost_usd: 2,
      cost_brl: 11,
    },
  ],
  time_series: [
    { timestamp: '2026-06-27T03:00:00Z', cost_usd: 10, cost_brl: 55 },
    { timestamp: '2026-06-28T03:00:00Z', cost_usd: 12.445455, cost_brl: 68.45 },
  ],
  history: {
    page: 1,
    per_page: 25,
    total_count: 2,
    rows: [
      {
        id: 2,
        created_at: '2026-06-28T11:00:00Z',
        resource: 'Assistente de respostas',
        account: { id: 85, name: 'Autonom.ia' },
        input_tokens: 100,
        cached_tokens: 20,
        output_tokens: 30,
        total_tokens: 130,
        cost_usd: 10,
        cost_brl: 55,
      },
    ],
  },
  ...overrides,
});

const mountPage = async (payload = makePayload()) => {
  CrmAiUsageAPI.get.mockResolvedValueOnce({ data: { payload } });
  const wrapper = mount(CrmAiUsagePage, {
    global: {
      stubs: {
        'fluent-icon': true,
      },
    },
  });
  await flushPromises();
  return wrapper;
};

describe('CrmAiUsagePage', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date('2026-06-28T12:00:00Z'));
    vi.clearAllMocks();
    CrmKanbanAPI.getReportAiVsHuman.mockResolvedValue({
      data: { payload: { ai_auto_moves: 0, ai_accepted: 0, ai_dismissed: 0 } },
    });
    Object.keys(emitterHandlers).forEach(key => {
      delete emitterHandlers[key];
    });
  });

  afterEach(() => {
    vi.useRealTimers();
  });

  it('renders cards and spend by resource with humanized labels', async () => {
    const wrapper = await mountPage();

    expect(wrapper.text()).toContain('AI Management');
    expect(wrapper.text()).toContain('live');
    expect(wrapper.text()).toContain('Weekly spend');
    expect(wrapper.text()).toContain('AI uses');
    expect(wrapper.text()).toContain('Automatic savings');
    expect(wrapper.text()).toContain('Average cost per use');
    expect(wrapper.text()).toContain('Assistente de respostas');
    expect(wrapper.text()).toContain('Base de conhecimento');
    expect(wrapper.text()).not.toContain('agente_resposta');
  });

  it('formats cost_brl as decimal money without treating it as cents', async () => {
    const wrapper = await mountPage();

    expect(wrapper.text()).toContain('R$123.45');
    expect(wrapper.text()).not.toContain('R$1.23');
  });

  it('applies ActionCable delta to cards, chart data and history without refetching', async () => {
    const wrapper = await mountPage();

    emitterHandlers[BUS_EVENTS.CRM_AI_USAGE_CREATED]({
      id: 3,
      account_id: 85,
      resource: 'Criação de e-mail',
      created_at: '2026-06-28T12:01:00Z',
      input_tokens: 70,
      cached_tokens: 10,
      output_tokens: 20,
      total_tokens: 90,
      cost_usd: 1,
    });
    await wrapper.vm.$nextTick();

    expect(CrmAiUsageAPI.get).toHaveBeenCalledTimes(1);
    expect(wrapper.text()).toContain('Criação de e-mail');
    expect(wrapper.text()).toContain('R$128.95');
    expect(wrapper.text()).toContain('3');
    expect(wrapper.find('tbody tr').text()).toContain('Criação de e-mail');
  });

  // #4085: o que roda na chave da plataforma conta como uso, à parte, e nunca entra no gasto da conta.
  it('shows what is on us apart, and a live use on us never changes the spend', async () => {
    const base = makePayload();
    const wrapper = await mountPage(
      makePayload({
        totals: { ...base.totals, usage_count: 5 },
        por_nossa_conta: { usage_count: 3 },
        history: {
          ...base.history,
          rows: [
            ...base.history.rows,
            {
              id: 1,
              created_at: '2026-06-28T10:00:00Z',
              resource: 'Guia da Plataforma',
              total_tokens: 15,
              por_nossa_conta: true,
            },
          ],
        },
      })
    );
    const onUs = () => wrapper.get('[data-por-nossa-conta]').text();

    expect(onUs()).toContain('On us');
    expect(onUs()).toContain("You don't pay for this.");
    expect(onUs()).toContain('3 uses');
    expect(wrapper.findAll('tbody tr')[1].text()).toContain('On us');

    emitterHandlers[BUS_EVENTS.CRM_AI_USAGE_CREATED]({
      id: 9,
      resource: 'Guia da Plataforma',
      created_at: '2026-06-28T12:01:00Z',
      total_tokens: 90,
      por_nossa_conta: true,
    });
    await wrapper.vm.$nextTick();

    expect(onUs()).toContain('4 uses');
    expect(wrapper.text()).toContain('R$123.45');
    expect(wrapper.get('[data-test-id="resource-bars"]').text()).not.toContain(
      'Guia da Plataforma'
    );

    emitterHandlers[BUS_EVENTS.CRM_AI_USAGE_CREATED]({
      id: 10,
      resource: 'Assistente de respostas',
      created_at: '2026-06-28T12:02:00Z',
      total_tokens: 90,
      cost_usd: 1,
    });
    await wrapper.vm.$nextTick();

    // R$ 123,45 + 5,50 divididos pelos 3 usos pagos, não pelos 7.
    expect(wrapper.text()).toContain('R$42.98');
  });

  it('does not count again a live use the report already brought', async () => {
    const wrapper = await mountPage();

    // Mais antigo que a primeira linha do histórico e fora dela: já está no total.
    emitterHandlers[BUS_EVENTS.CRM_AI_USAGE_CREATED]({
      id: 1,
      resource: 'Assistente de respostas',
      created_at: '2026-06-28T11:00:00Z',
      total_tokens: 130,
      cost_usd: 1,
    });
    await wrapper.vm.$nextTick();

    expect(wrapper.text()).toContain('R$123.45');
    expect(wrapper.text()).not.toContain('R$128.95');
  });

  it('counts a live use that was saved after the report but took an earlier id', async () => {
    const base = makePayload();
    const [linha] = base.history.rows;
    const wrapper = await mountPage({
      ...base,
      history: { ...base.history, rows: [{ ...linha, id: 5 }, linha] },
    });
    const usoAoVivo = {
      id: 4,
      resource: 'Assistente de respostas',
      created_at: '2026-06-28T11:00:00Z',
      total_tokens: 130,
      cost_usd: 1,
    };

    emitterHandlers[BUS_EVENTS.CRM_AI_USAGE_CREATED](usoAoVivo);
    await wrapper.vm.$nextTick();
    expect(wrapper.text()).toContain('R$128.95');

    // O mesmo uso de novo, ou um que já estava na página, não soma outra vez.
    emitterHandlers[BUS_EVENTS.CRM_AI_USAGE_CREATED](usoAoVivo);
    emitterHandlers[BUS_EVENTS.CRM_AI_USAGE_CREATED]({ ...usoAoVivo, id: 5 });
    await wrapper.vm.$nextTick();
    expect(wrapper.text()).toContain('R$128.95');
  });

  it('shows an old use nobody knows who paid for without a value', async () => {
    const base = makePayload();
    const [pago] = base.history.rows;
    const { cost_usd: usd, cost_brl: brl, ...antigo } = pago;
    const wrapper = await mountPage({
      ...base,
      history: { ...base.history, rows: [pago, { ...antigo, id: 1 }] },
    });
    expect(wrapper.findAll('tbody tr')[1].text()).toContain('—');

    // Ao vivo, o que vem sem valor não mexe no gasto.
    emitterHandlers[BUS_EVENTS.CRM_AI_USAGE_CREATED]({
      id: 10,
      resource: 'Assistente de respostas',
      created_at: '2026-06-28T12:02:00Z',
      total_tokens: 130,
    });
    await wrapper.vm.$nextTick();
    expect(wrapper.text()).toContain('R$123.45');
    expect(wrapper.text()).toContain('R$61.73');
    expect(wrapper.get('tbody tr').text()).toContain('—');
  });

  it('says some older uses are not in the spend only when the period has any', async () => {
    const textoDoTopo = async totals => {
      const base = makePayload();
      const wrapper = await mountPage({
        ...base,
        totals: { ...base.totals, ...totals },
      });
      return wrapper.get('header').text();
    };

    const aviso = 'Spending does not include some older uses.';
    expect(await textoDoTopo({ sem_valor_count: 3 })).toContain(aviso);
    expect(await textoDoTopo({ sem_valor_count: 0 })).not.toContain(aviso);
  });

  it('measures by uses when nobody knows who paid for any of them, until the first one with a value', async () => {
    const wrapper = await mountPage(
      makePayload({
        totals: { usage_count: 7 },
        spend_by_resource: [{ resource: 'Resumos', usage_count: 7 }],
        time_series: [{ timestamp: '2026-06-28T00:00:00Z', usage_count: 7 }],
      })
    );

    expect(wrapper.text()).toContain('See how much AI was used.');
    expect(wrapper.text()).not.toContain('handles finance');
    expect(wrapper.text()).toContain('7 uses');
    expect(wrapper.text()).not.toContain('—');
    expect(wrapper.text()).not.toContain('R$');

    const comGasto = makePayload();
    comGasto.history.rows[0].id = 9;
    CrmAiUsageAPI.get.mockResolvedValueOnce({ data: { payload: comGasto } });
    const aoVivo = id => ({
      id,
      resource: 'Resumos',
      created_at: '2026-06-28T12:01:00Z',
      total_tokens: 130,
      cost_usd: 1,
    });
    emitterHandlers[BUS_EVENTS.CRM_AI_USAGE_CREATED](aoVivo(9));
    // Chega enquanto o relatório é relido: espera, e entra depois.
    emitterHandlers[BUS_EVENTS.CRM_AI_USAGE_CREATED](aoVivo(10));
    await flushPromises();
    expect(CrmAiUsageAPI.get).toHaveBeenCalledTimes(2);
    // Até agora, no relógio do servidor, e não até a abertura da tela.
    expect(CrmAiUsageAPI.get.mock.calls[1][0]).not.toHaveProperty('until');
    expect(wrapper.text()).toContain('R$128.95');
  });

  it('leaves the line out when nothing ran on us', async () => {
    const wrapper = await mountPage();

    expect(wrapper.find('[data-por-nossa-conta]').exists()).toBe(false);
  });

  // #4231: o dia é o da conta, qualquer que seja o relógio do computador.
  it('puts each use in the day of the account, also the ones that come live', async () => {
    const wrapper = await mountPage();
    const grafico = () => wrapper.findComponent({ name: 'BarChart' });
    const aoVivo = async (id, quando) => {
      emitterHandlers[BUS_EVENTS.CRM_AI_USAGE_CREATED]({
        id,
        resource: 'Resumos',
        created_at: quando,
        total_tokens: 90,
        cost_usd: 1,
      });
      await wrapper.vm.$nextTick();
    };
    expect(CrmAiUsageAPI.get).toHaveBeenCalledWith({
      last_days: 7,
      group_by: 'day',
    });
    expect(grafico().text()).toBe('27,28');

    // 23:59 do dia 27 e 00:01 do dia 28, em Brasília.
    await aoVivo(8, '2026-06-28T02:59:00Z');
    await aoVivo(9, '2026-06-28T03:01:00Z');
    expect(grafico().text()).toBe('27,28');
    expect(grafico().props('data').series[0].data).toEqual([60.5, 73.95]);
    expect(wrapper.findAll('tbody tr')[1].text()).toContain('06/27');
    // Antes do primeiro dia da semana, não entra.
    await aoVivo(10, '2026-06-22T02:59:00Z');
    expect(grafico().text()).toBe('27,28');
  });

  it('reads the report again when the day turns, and exports the period on the screen', async () => {
    const base = makePayload();
    const wrapper = await mountPage(base);
    CrmAiUsageAPI.export.mockRejectedValue(new Error('sem arquivo no teste'));
    const baixar = () =>
      wrapper.vm.exportCsv().catch(() => CrmAiUsageAPI.export.mock.lastCall[0]);

    expect(await baixar()).toEqual({
      since: base.period.since,
      group_by: 'day',
      export_format: 'csv',
    });

    const amanha = {
      ...base.period,
      since: '2026-06-23T00:00:00-03:00',
      until: '2026-06-29T00:05:00-03:00',
    };
    CrmAiUsageAPI.get.mockResolvedValueOnce({
      data: { payload: makePayload({ period: amanha }) },
    });
    const usoAoVivo = (id, quando) =>
      emitterHandlers[BUS_EVENTS.CRM_AI_USAGE_CREATED]({
        id,
        resource: 'Resumos',
        created_at: quando,
        total_tokens: 90,
        cost_usd: 1,
      });
    // 23:59 ainda é o dia do relatório; 00:05 já é outro.
    usoAoVivo(8, '2026-06-29T02:59:00Z');
    expect(CrmAiUsageAPI.get).toHaveBeenCalledTimes(1);
    usoAoVivo(9, '2026-06-29T03:05:00Z');
    await flushPromises();

    expect(CrmAiUsageAPI.get).toHaveBeenCalledTimes(2);
    expect(await baixar()).toMatchObject({ since: amanha.since });

    // Baixou antes de o mês chegar: sai o mês, e não a semana que ainda está na tela.
    CrmAiUsageAPI.get.mockReturnValueOnce(new Promise(() => {}));
    await wrapper
      .findAll('button')
      .find(button => button.text() === 'Month')
      .trigger('click');
    expect(await baixar()).toEqual({
      last_days: 30,
      group_by: 'day',
      export_format: 'csv',
    });
  });

  it('keeps apart the hour that repeats when daylight saving time ends', async () => {
    const horas = ['2026-11-01T05:00:00Z', '2026-11-01T06:00:00Z'];
    const base = makePayload();
    const wrapper = await mountPage();
    CrmAiUsageAPI.get.mockResolvedValueOnce({
      data: {
        payload: {
          ...base,
          period: {
            since: '2026-11-01T00:00:00-04:00',
            until: '2026-11-01T01:20:00-05:00',
            group_by: 'hour',
            timezone: 'America/New_York',
          },
          time_series: horas.map(timestamp => ({
            timestamp,
            cost_usd: 0,
            cost_brl: 0,
          })),
        },
      },
    });
    await wrapper
      .findAll('button')
      .find(button => button.text() === 'Today')
      .trigger('click');
    await flushPromises();
    emitterHandlers[BUS_EVENTS.CRM_AI_USAGE_CREATED]({
      id: 9,
      resource: 'Resumos',
      created_at: '2026-11-01T06:30:00Z',
      total_tokens: 90,
      cost_usd: 1,
    });
    await wrapper.vm.$nextTick();

    const grafico = wrapper.findComponent({ name: 'BarChart' });
    expect(grafico.props('data').series[0].data).toEqual([0, 5.5]);
  });

  it('uses the bar of the day also when that day has no midnight', async () => {
    const base = makePayload();
    const wrapper = await mountPage({
      ...base,
      period: {
        since: '2026-08-31T00:00:00-04:00',
        until: '2026-09-06T11:00:00-03:00',
        group_by: 'day',
        timezone: 'America/Santiago',
      },
      // Em Santiago, o dia 6 começa à 01:00.
      time_series: ['2026-09-05T04:00:00Z', '2026-09-06T04:00:00Z'].map(
        timestamp => ({ timestamp, cost_usd: 0, cost_brl: 0 })
      ),
    });
    emitterHandlers[BUS_EVENTS.CRM_AI_USAGE_CREATED]({
      id: 9,
      resource: 'Resumos',
      created_at: '2026-09-06T15:00:00Z',
      total_tokens: 90,
      cost_usd: 1,
    });
    await wrapper.vm.$nextTick();

    const grafico = wrapper.findComponent({ name: 'BarChart' });
    expect(grafico.text()).toBe('5,6');
    expect(grafico.props('data').series[0].data).toEqual([0, 5.5]);
  });

  it('follows an account in another time zone', async () => {
    const base = makePayload();
    const wrapper = await mountPage({
      ...base,
      period: { ...base.period, timezone: 'Asia/Tokyo' },
      time_series: [
        { timestamp: '2026-06-27T15:00:00Z', cost_usd: 10, cost_brl: 55 },
      ],
    });

    expect(wrapper.get('[data-test-id="bar-chart"]').text()).toBe('28');
    // 11:00 em UTC são 20:00 em Tóquio.
    expect(wrapper.get('tbody tr').text()).toContain('8:00');
  });

  it('never shows a paid use as free', async () => {
    const base = makePayload();
    const [linha] = base.history.rows;
    const custo = async valores => {
      const wrapper = await mountPage({
        ...base,
        history: { ...base.history, rows: [{ ...linha, ...valores }] },
      });
      return wrapper.get('tbody td:last-child').text();
    };

    expect(await custo({ cost_usd: 0.0005, cost_brl: 0.00275 })).toBe(
      'less than R$0.01'
    );
    expect(await custo({ cost_usd: 0.0005, cost_brl: null })).toBe(
      'less than $0.01'
    );
    expect(await custo({ cost_usd: 0.002, cost_brl: 0.011 })).toBe('R$0.01');
    expect(await custo({ cost_usd: 0, cost_brl: 0 })).toBe('R$0.00');
  });

  // #1969: sem financial_view o servidor manda só contagens; a tela mostra uso, nunca dinheiro.
  it('shows usage without money when the payload has no values', async () => {
    const wrapper = await mountPage({
      account: { id: 85, name: 'Autonom.ia' },
      period: makePayload().period,
      com_valores: false,
      totals: { usage_count: 2 },
      spend_by_resource: [
        { resource: 'Assistente de respostas', usage_count: 2 },
      ],
      time_series: [{ timestamp: '2026-06-28T00:00:00Z', usage_count: 2 }],
      history: {
        page: 1,
        per_page: 25,
        total_count: 1,
        rows: [
          {
            id: 2,
            created_at: '2026-06-28T11:00:00Z',
            resource: 'Assistente de respostas',
            account: { id: 85, name: 'Autonom.ia' },
            total_tokens: 130,
          },
        ],
      },
    });

    expect(wrapper.text()).toContain('AI uses');
    expect(wrapper.text()).toContain('Usage by feature');
    expect(wrapper.text()).toContain('See how much AI was used');
    expect(wrapper.text()).toContain('2 uses');
    expect(wrapper.text()).not.toContain('R$');
    expect(wrapper.text()).not.toContain('Weekly spend');

    emitterHandlers[BUS_EVENTS.CRM_AI_USAGE_CREATED]({
      id: 3,
      account_id: 85,
      resource: 'Assistente de respostas',
      created_at: '2026-06-28T12:01:00Z',
      total_tokens: 90,
    });
    await wrapper.vm.$nextTick();

    expect(wrapper.text()).toContain('3 uses');
    expect(wrapper.text()).not.toContain('R$');
  });

  it('keeps the chosen period, and the use that came meanwhile, whatever order the answers land in', async () => {
    const respostas = [];
    CrmAiUsageAPI.get.mockImplementation(
      () =>
        new Promise((resolve, reject) => {
          respostas.push({ resolve, reject });
        })
    );
    const wrapper = mount(CrmAiUsagePage, {
      global: { stubs: { 'fluent-icon': true } },
    });
    const escolher = nome =>
      wrapper
        .findAll('button')
        .find(button => button.text() === nome)
        .trigger('click');
    await escolher('Today');
    emitterHandlers[BUS_EVENTS.CRM_AI_USAGE_CREATED]({
      id: 10,
      resource: 'Resumos',
      created_at: '2026-06-28T12:00:00Z',
      total_tokens: 130,
      cost_usd: 1,
    });

    // A resposta da semana chega primeiro, e depois a de hoje.
    const semana = makePayload();
    semana.totals.period_spend = { cost_usd: 100, cost_brl: 550 };
    respostas[0].resolve({ data: { payload: semana } });
    await flushPromises();
    expect(wrapper.text()).not.toContain('R$555.50');
    respostas[1].resolve({ data: { payload: makePayload() } });
    await flushPromises();
    expect(wrapper.text()).toContain('R$128.95');

    // A do mês falha depois de a pessoa já ter voltado para hoje.
    await escolher('Month');
    await escolher('Today');
    respostas[3].resolve({ data: { payload: makePayload() } });
    await flushPromises();
    respostas[2].reject(new Error('rede'));
    await flushPromises();
    expect(wrapper.text()).toContain('R$123.45');
    expect(wrapper.text()).not.toContain('Could not load AI usage');
    CrmAiUsageAPI.get.mockReset();
  });

  it('refetches on period change with the selected group_by', async () => {
    const wrapper = await mountPage();
    CrmAiUsageAPI.get.mockResolvedValueOnce({
      data: { payload: makePayload({ time_series: [] }) },
    });

    await wrapper
      .findAll('button')
      .find(button => button.text() === 'Month')
      .trigger('click');
    await flushPromises();

    expect(CrmAiUsageAPI.get).toHaveBeenCalledTimes(2);
    expect(CrmAiUsageAPI.get).toHaveBeenLastCalledWith({
      last_days: 30,
      group_by: 'day',
    });
    expect(wrapper.text()).toContain('Spend in 30 days');
    expect(wrapper.text()).toContain('Spend in 30 days (by day)');
  });

  // #2000 — o "IA vs humano" saiu de Números e virou esta frase, sobre todos os funis que a pessoa vê.
  it('says in one sentence what the AI did in the stages, for all visible pipelines', async () => {
    CrmKanbanAPI.getReportAiVsHuman.mockResolvedValue({
      data: { payload: { ai_auto_moves: 3, ai_accepted: 2, ai_dismissed: 1 } },
    });
    const wrapper = await mountPage();

    expect(CrmKanbanAPI.getReportAiVsHuman).toHaveBeenCalledWith(
      expect.objectContaining({ todos_os_funis: true })
    );
    const bloco = wrapper.get('[data-ia-vs-humano]');
    expect(bloco.text()).toContain('What the AI did in the pipeline');
    expect(bloco.get('[data-ia-vs-humano-frase]').text()).toBe(
      'In this period, the AI moved customers to another stage on its own 3 times. It also suggested changes: the team accepted 2 and turned down 1.'
    );
  });

  it('says it moved no one on its own when the team only judged suggestions', async () => {
    CrmKanbanAPI.getReportAiVsHuman.mockResolvedValue({
      data: { payload: { ai_auto_moves: 0, ai_accepted: 1, ai_dismissed: 0 } },
    });
    const wrapper = await mountPage();

    expect(wrapper.get('[data-ia-vs-humano-frase]').text()).toBe(
      'In this period, the AI did not move anyone to another stage on its own. It also suggested changes: the team accepted 1 and turned down 0.'
    );
  });

  it('says plainly when the AI did nothing in the stages', async () => {
    const wrapper = await mountPage();

    expect(wrapper.get('[data-ia-vs-humano-frase]').text()).toBe(
      'In this period, the AI did not move anyone to another stage, nor suggest changes.'
    );
  });

  it('leaves the sentence out, and the rest of the page in, when the reading fails', async () => {
    CrmKanbanAPI.getReportAiVsHuman.mockRejectedValue(new Error('403'));
    const wrapper = await mountPage();

    expect(wrapper.find('[data-ia-vs-humano]').exists()).toBe(false);
    expect(wrapper.text()).toContain('AI uses');
  });

  it('reads the sentence again for the new period', async () => {
    const wrapper = await mountPage();
    const mes = {
      ...makePayload().period,
      since: '2026-05-30T00:00:00-03:00',
    };
    CrmAiUsageAPI.get.mockResolvedValueOnce({
      data: { payload: makePayload({ period: mes }) },
    });

    await wrapper
      .findAll('button')
      .find(button => button.text() === 'Month')
      .trigger('click');
    await flushPromises();

    expect(CrmKanbanAPI.getReportAiVsHuman).toHaveBeenCalledTimes(2);
    // O mesmo período do relatório, no relógio da conta.
    expect(CrmKanbanAPI.getReportAiVsHuman).toHaveBeenLastCalledWith(
      expect.objectContaining({ since: mes.since, until: mes.until })
    );
  });
});
