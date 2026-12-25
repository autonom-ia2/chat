<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { startOfDay } from 'date-fns';
import { utcToZonedTime } from 'date-fns-tz';
import { useLocale } from 'shared/composables/useLocale';
import { useEmitter } from 'dashboard/composables/emitter';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import CrmAiUsageAPI from 'dashboard/api/crmAiUsage';

import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import ReportMetricCard from 'dashboard/routes/dashboard/settings/reports/components/ReportMetricCard.vue';
import BarChart from 'shared/components/charts/BarChart.vue';
import FraseIaVsHumano from '../components/gestaoIa/FraseIaVsHumano.vue';

const { t } = useI18n();
const { resolvedLocale } = useLocale();

const PERIODS = [
  { key: 'TODAY', days: 1, groupBy: 'hour' },
  { key: 'WEEK', days: 7, groupBy: 'day' },
  { key: 'MONTH', days: 30, groupBy: 'day' },
];

const PERIOD_SPEND_LABEL_KEYS = {
  TODAY: 'CRM_AI_USAGE.KPI.SPEND_BY_PERIOD.TODAY',
  WEEK: 'CRM_AI_USAGE.KPI.SPEND_BY_PERIOD.WEEK',
  MONTH: 'CRM_AI_USAGE.KPI.SPEND_BY_PERIOD.MONTH',
};

const PERIOD_SERIES_LABEL_KEYS = {
  TODAY: 'CRM_AI_USAGE.SECTIONS.SPEND_BY_PERIOD.TODAY',
  WEEK: 'CRM_AI_USAGE.SECTIONS.SPEND_BY_PERIOD.WEEK',
  MONTH: 'CRM_AI_USAGE.SECTIONS.SPEND_BY_PERIOD.MONTH',
};

const WIDTH_CLASSES = [
  'w-0',
  'w-[5%]',
  'w-[10%]',
  'w-[15%]',
  'w-[20%]',
  'w-[25%]',
  'w-[30%]',
  'w-[35%]',
  'w-[40%]',
  'w-[45%]',
  'w-[50%]',
  'w-[55%]',
  'w-[60%]',
  'w-[65%]',
  'w-[70%]',
  'w-[75%]',
  'w-[80%]',
  'w-[85%]',
  'w-[90%]',
  'w-[95%]',
  'w-full',
];

const selectedPeriodKey = ref('WEEK');
const payload = ref(null);
const doRelatorio = ref({ ids: new Set(), desde: 0 });
const isLoading = ref(true);
const loadError = ref(false);
const isExporting = ref(false);
// Os usos que chegam ao vivo durante uma leitura do relatório esperam por ela.
const naEspera = [];
// Trocou o período no meio da leitura: só a última vale.
let ultimaLeitura = 0;

const selectedPeriod = computed(
  () =>
    PERIODS.find(period => period.key === selectedPeriodKey.value) || PERIODS[1]
);

// O servidor é quem sabe o fuso da conta: a tela pede os dias, e ele devolve onde o período começa e termina.
const requestParams = computed(() => ({
  last_days: selectedPeriod.value.days,
  group_by: selectedPeriod.value.groupBy,
}));
const reportPeriod = computed(() => payload.value?.period || {});

const totals = computed(() => payload.value?.totals || {});
// #1969: os valores em dinheiro são os custos da conta (administrador ou Financeiro em Ver). Sem eles o servidor manda
// só uso e tokens, e a página mede tudo pelo número de usos.
const podeVerValores = computed(() => payload.value?.com_valores === true);
// Sem gasto no relatório, só há uso antigo de que não se sabe quem pagou: também mede pelos usos.
const comValores = computed(
  () => podeVerValores.value && totals.value.period_spend != null
);
const metricOf = row =>
  Number((comValores.value ? row?.cost_usd : row?.usage_count) || 0);
const exchangeRate = computed(() => payload.value?.exchange_rate || {});
const rateUnavailable = computed(
  () => exchangeRate.value.rate_unavailable === true
);
const spendByResource = computed(() => payload.value?.spend_by_resource || []);
// #4085: o que roda na chave da plataforma, só com o número de usos. Não entra no gasto nem nos recursos.
const onUsCount = computed(() =>
  Number(payload.value?.por_nossa_conta?.usage_count || 0)
);
const historyRows = computed(() => payload.value?.history?.rows || []);
const timeSeries = computed(() => payload.value?.time_series || []);

const formatNumber = value =>
  new Intl.NumberFormat(resolvedLocale.value).format(Number(value || 0));

const onUsLabel = computed(() =>
  t(
    'CRM_AI_USAGE.SEM_VALORES.USOS',
    { n: formatNumber(onUsCount.value) },
    onUsCount.value
  )
);

const formatMoney = (value, currency = 'BRL') =>
  new Intl.NumberFormat(resolvedLocale.value, {
    style: 'currency',
    currency,
  }).format(Number(value || 0));

// O que custou menos de um centavo não vira zero: pareceria grátis.
const formatCost = (value, currency) =>
  value > 0 && value < 0.01
    ? t('CRM_AI_USAGE.LESS_THAN', { value: formatMoney(0.01, currency) })
    : formatMoney(value, currency);

// Sem valor é "não se sabe quem pagou", e não zero.
const formatMoneyPayload = value => {
  if (value?.cost_usd == null) return '—';
  if (value.rate_unavailable || value.cost_brl == null) {
    return formatCost(value.cost_usd, 'USD');
  }
  return formatCost(value.cost_brl, 'BRL');
};

// Toda data da página sai no fuso da conta, o mesmo que corta o dia no gráfico.
const formatDate = (date, formato) =>
  new Intl.DateTimeFormat(resolvedLocale.value, {
    ...formato,
    timeZone: reportPeriod.value.timezone,
  }).format(date);

// No celular a data cabe numa linha: "23/12, 14:12".
const DATA_CURTA = {
  day: '2-digit',
  month: '2-digit',
  hour: '2-digit',
  minute: '2-digit',
};
const DATA_INTEIRA = { dateStyle: 'medium', timeStyle: 'short' };
const formatDateTime = (value, formato = DATA_INTEIRA) => {
  if (!value) return '—';
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return '—';
  return formatDate(date, formato);
};

const formatBucket = value => {
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return value;
  if (selectedPeriod.value.groupBy === 'hour') {
    return formatDate(date, { hour: '2-digit', minute: '2-digit' });
  }
  // Na semana, só o dia: com o mês, a data não cabe embaixo da barra no celular. Em 30 dias o mesmo dia pode vir de dois
  // meses.
  const umaSemana = selectedPeriod.value.key === 'WEEK';
  return formatDate(
    date,
    umaSemana ? { day: 'numeric' } : { day: '2-digit', month: '2-digit' }
  );
};

const moneyForDelta = delta => {
  const costUsd = Number(delta?.cost_usd || 0);
  const rate = exchangeRate.value.rate;
  if (!rateUnavailable.value && rate) {
    return { cost_usd: costUsd, cost_brl: costUsd * Number(rate) };
  }
  return { cost_usd: costUsd, cost_brl: null, rate_unavailable: true };
};

const addMoney = (left = {}, right = {}) => ({
  cost_usd: Number(left.cost_usd || 0) + Number(right.cost_usd || 0),
  cost_brl:
    left.cost_brl == null || right.cost_brl == null
      ? null
      : Number(left.cost_brl || 0) + Number(right.cost_brl || 0),
  rate_unavailable: left.rate_unavailable || right.rate_unavailable,
});

const maxResourceSpend = computed(() =>
  Math.max(0, ...spendByResource.value.map(metricOf))
);

const widthClass = percentage => {
  if (!percentage) return WIDTH_CLASSES[0];
  const index = Math.max(1, Math.min(20, Math.ceil(percentage / 5)));
  return WIDTH_CLASSES[index];
};

const resourceRows = computed(() =>
  spendByResource.value.map(row => ({
    ...row,
    widthClass: widthClass((metricOf(row) / maxResourceSpend.value) * 100),
  }))
);

const hasResourceSpend = computed(() =>
  spendByResource.value.some(row => metricOf(row) > 0)
);

const resourceValue = row =>
  comValores.value
    ? formatMoneyPayload(row)
    : t(
        'CRM_AI_USAGE.SEM_VALORES.USOS',
        { n: formatNumber(row.usage_count) },
        Number(row.usage_count || 0)
      );

const chartMoneyKey = computed(() =>
  rateUnavailable.value ? 'cost_usd' : 'cost_brl'
);
const periodSpendLabel = computed(() => {
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return t(PERIOD_SPEND_LABEL_KEYS[selectedPeriod.value.key]);
});
const periodSeriesLabel = computed(() => {
  if (!comValores.value)
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    return t(`CRM_AI_USAGE.SEM_VALORES.SERIE.${selectedPeriod.value.key}`);
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return t(PERIOD_SERIES_LABEL_KEYS[selectedPeriod.value.key]);
});
const emptyLabel = section =>
  comValores.value
    ? // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      t(`CRM_AI_USAGE.EMPTY.${section}`)
    : t('CRM_AI_USAGE.SEM_VALORES.VAZIO');
const headerDescription = computed(() => {
  // Com uso antigo sem valor no período, a soma pode ser menor que o gasto real.
  if (comValores.value && totals.value.sem_valor_count)
    return t('CRM_AI_USAGE.HEADER.DESCRICAO_PARCIAL');
  if (comValores.value || !payload.value)
    return t('CRM_AI_USAGE.HEADER.DESCRIPTION');
  return podeVerValores.value
    ? t('CRM_AI_USAGE.SEM_VALORES.DESCRICAO_USOS')
    : t('CRM_AI_USAGE.SEM_VALORES.DESCRICAO');
});
const resourceSectionLabel = computed(() =>
  comValores.value
    ? t('CRM_AI_USAGE.SECTIONS.SPEND_BY_RESOURCE')
    : t('CRM_AI_USAGE.SEM_VALORES.POR_RECURSO')
);

// #1876: formato do @chatwoot/viz (categories/series); o antigo labels/datasets deixava o gráfico vazio desde o #15458.
const weeklySpendChart = computed(() => ({
  categories: timeSeries.value.map(point => formatBucket(point.timestamp)),
  series: [
    {
      id: 'spend',
      label: periodSeriesLabel.value,
      color: '#2563eb',
      data: timeSeries.value.map(point =>
        comValores.value
          ? (point[chartMoneyKey.value] ?? point.cost_usd)
          : Number(point.usage_count || 0)
      ),
    },
  ],
}));

const hasTimeSeries = computed(() =>
  timeSeries.value.some(point => metricOf(point) > 0)
);

const allTopCards = computed(() => [
  {
    key: 'SPEND',
    label: periodSpendLabel.value,
    value: formatMoneyPayload(totals.value.period_spend),
    infoText: t('CRM_AI_USAGE.KPI.SPEND_INFO'),
  },
  {
    key: 'USAGE',
    label: t('CRM_AI_USAGE.KPI.USAGE'),
    value: formatNumber(totals.value.usage_count),
    infoText: t('CRM_AI_USAGE.KPI.USAGE_INFO'),
  },
  {
    key: 'SAVINGS',
    label: t('CRM_AI_USAGE.KPI.SAVINGS'),
    value: formatMoneyPayload(totals.value.cache_savings),
    infoText: t('CRM_AI_USAGE.KPI.SAVINGS_INFO', {
      percentage: totals.value.cache_savings_pct || 0,
    }),
  },
  {
    key: 'AVERAGE',
    label: t('CRM_AI_USAGE.KPI.AVERAGE'),
    value: formatMoneyPayload(totals.value.average_cost),
    infoText: t('CRM_AI_USAGE.KPI.AVERAGE_INFO'),
  },
]);
const topCards = computed(() =>
  comValores.value
    ? allTopCards.value
    : allTopCards.value.filter(card => card.key === 'USAGE')
);

const fetchUsage = async () => {
  ultimaLeitura += 1;
  const leitura = ultimaLeitura;
  isLoading.value = true;
  loadError.value = false;
  try {
    // Sem `until`, o servidor vai até agora: a recarga traz também o uso que acabou de chegar.
    const { data } = await CrmAiUsageAPI.get(requestParams.value);
    if (leitura !== ultimaLeitura) return;
    payload.value = data.payload;
    const ids = historyRows.value.map(row => row.id);
    const temMais = data.payload.history?.total_count > ids.length;
    doRelatorio.value = {
      ids: new Set(ids),
      desde: temMais ? Math.min(...ids) : 0,
    };
  } catch (error) {
    if (leitura === ultimaLeitura) loadError.value = true;
  } finally {
    if (leitura === ultimaLeitura) isLoading.value = false;
  }
};

const exportCsv = async () => {
  isExporting.value = true;
  try {
    // O mesmo começo da tela, até agora: o que chegou ao vivo também sai. Sem o relatório do período escolhido na tela,
    // vai o pedido dele.
    const semRelatorio = isLoading.value || loadError.value;
    const { last_days: lastDays, group_by: groupBy } = requestParams.value;
    const { data } = await CrmAiUsageAPI.export({
      ...(semRelatorio
        ? { last_days: lastDays }
        : { since: reportPeriod.value.since }),
      group_by: groupBy,
      export_format: 'csv',
    });
    const url = URL.createObjectURL(data);
    const link = document.createElement('a');
    link.setAttribute('href', url);
    link.setAttribute('download', 'crm-ai-usage-report.csv');
    link.click();
    URL.revokeObjectURL(url);
  } finally {
    isExporting.value = false;
  }
};

const temValor = delta => comValores.value && delta.cost_usd != null;

const applyDeltaToTotals = delta => {
  const currentTotals = totals.value;
  const usageCount = Number(currentTotals.usage_count || 0) + 1;
  if (delta.por_nossa_conta) {
    payload.value.por_nossa_conta = { usage_count: onUsCount.value + 1 };
  }
  if (!temValor(delta)) {
    payload.value.totals = { ...currentTotals, usage_count: usageCount };
    return;
  }
  const periodSpend = addMoney(
    currentTotals.period_spend,
    moneyForDelta(delta)
  );
  const paidCount = Number(currentTotals.paid_count || 0) + 1;
  payload.value.totals = {
    ...currentTotals,
    usage_count: usageCount,
    paid_count: paidCount,
    period_spend: periodSpend,
    average_cost: {
      cost_usd: periodSpend.cost_usd / paidCount,
      cost_brl:
        periodSpend.cost_brl == null ? null : periodSpend.cost_brl / paidCount,
      rate_unavailable: periodSpend.rate_unavailable,
    },
  };
};

const applyDeltaToResource = delta => {
  const money = comValores.value
    ? moneyForDelta(delta)
    : { cost_usd: 0, cost_brl: null };
  const resource = delta.resource || t('CRM_AI_USAGE.RESOURCE_FALLBACK');
  const rows = [...spendByResource.value];
  const index = rows.findIndex(row => row.resource === resource);
  const base =
    index >= 0
      ? rows[index]
      : {
          resource,
          usage_count: 0,
          input_tokens: 0,
          cached_tokens: 0,
          output_tokens: 0,
          cost_usd: 0,
          cost_brl: rateUnavailable.value ? null : 0,
        };
  const updated = {
    ...base,
    usage_count: Number(base.usage_count || 0) + 1,
    input_tokens:
      Number(base.input_tokens || 0) + Number(delta.input_tokens || 0),
    cached_tokens:
      Number(base.cached_tokens || 0) + Number(delta.cached_tokens || 0),
    output_tokens:
      Number(base.output_tokens || 0) + Number(delta.output_tokens || 0),
    cost_usd: Number(base.cost_usd || 0) + money.cost_usd,
    cost_brl:
      base.cost_brl == null || money.cost_brl == null
        ? null
        : Number(base.cost_brl || 0) + money.cost_brl,
    rate_unavailable: base.rate_unavailable || money.rate_unavailable,
  };

  if (index >= 0) {
    rows.splice(index, 1, updated);
  } else {
    rows.push(updated);
  }
  payload.value.spend_by_resource = rows.sort(
    (left, right) => metricOf(right) - metricOf(left)
  );
};

const accountClock = value =>
  utcToZonedTime(value, reportPeriod.value.timezone);

const accountDay = value => startOfDay(accountClock(value)).getTime();

// O começo da hora no relógio da conta. Volta os minutos sem passar pela hora local: no fim do horário de verão, a hora
// que se repete são duas barras.
const hourStart = value => {
  const minutos = accountClock(value).getMinutes();
  const date = new Date(value);
  date.setUTCMinutes(date.getUTCMinutes() - minutos, 0, 0);
  return date;
};

// A barra em que o servidor pôs, ou poria, este uso.
const isInBucket = (point, value) =>
  selectedPeriod.value.groupBy === 'hour'
    ? hourStart(point.timestamp).getTime() === hourStart(value).getTime()
    : accountDay(point.timestamp) === accountDay(value);

const applyDeltaToSeries = delta => {
  const series = [...timeSeries.value];
  const index = series.findIndex(point => isInBucket(point, delta.created_at));
  const base =
    index >= 0
      ? series[index]
      : {
          timestamp: hourStart(delta.created_at).toISOString(),
          usage_count: 0,
          ...(comValores.value && {
            cost_usd: 0,
            cost_brl: rateUnavailable.value ? null : 0,
          }),
        };
  const usageCount = Number(base.usage_count || 0) + 1;
  const updated = temValor(delta)
    ? {
        ...addMoney(
          base.cost_usd == null ? moneyForDelta({}) : base,
          moneyForDelta(delta)
        ),
        usage_count: usageCount,
      }
    : { usage_count: usageCount };

  if (index >= 0) {
    series.splice(index, 1, { ...base, ...updated });
  } else {
    series.push({ ...base, ...updated });
  }
  payload.value.time_series = series.sort(
    (left, right) => new Date(left.timestamp) - new Date(right.timestamp)
  );
};

const applyDeltaToHistory = delta => {
  const rows = [...historyRows.value];
  rows.unshift({
    id: delta.id,
    created_at: delta.created_at,
    resource: delta.resource || t('CRM_AI_USAGE.RESOURCE_FALLBACK'),
    account: payload.value.account,
    input_tokens: delta.input_tokens,
    cached_tokens: delta.cached_tokens,
    output_tokens: delta.output_tokens,
    total_tokens: delta.total_tokens,
    ...(delta.por_nossa_conta ? { por_nossa_conta: true } : {}),
    ...(temValor(delta) ? moneyForDelta(delta) : {}),
  });

  payload.value.history = {
    ...(payload.value.history || {}),
    total_count: Number(payload.value.history?.total_count || 0) + 1,
    rows: rows.slice(0, payload.value.history?.per_page || 25),
  };
};

const applyRealtimeUsage = delta => {
  if (isLoading.value) {
    naEspera.push(delta);
    return;
  }
  if (!payload.value) return;
  // O aviso sai de uma fila: o uso pode já ter vindo no relatório, até fora da primeira página do histórico. Um id no meio
  // da página que não veio nela é novo: foi gravado depois da leitura.
  const { ids, desde } = doRelatorio.value;
  if (ids.has(delta?.id) || delta?.id < desde) return;
  if (historyRows.value.some(row => row.id === delta?.id)) return;

  const createdAt = new Date(delta?.created_at);
  if (
    Number.isNaN(createdAt.getTime()) ||
    createdAt < new Date(reportPeriod.value.since)
  )
    return;

  // Virou o dia na conta: o relatório recomeça, sem o gasto de ontem em Hoje.
  const virouODia =
    accountDay(createdAt) > accountDay(reportPeriod.value.until);
  // O primeiro uso com valor: a tela passa a mostrar o gasto.
  const primeiroValor =
    podeVerValores.value && !comValores.value && delta.cost_usd != null;
  if (virouODia || primeiroValor) {
    fetchUsage();
    return;
  }

  applyDeltaToTotals(delta);
  // Quem não vê valores vê os usos por recurso; quem vê, só o que tem valor.
  if (temValor(delta) || (!comValores.value && !delta.por_nossa_conta))
    applyDeltaToResource(delta);
  applyDeltaToSeries(delta);
  applyDeltaToHistory(delta);
};

watch(selectedPeriodKey, fetchUsage);
watch(isLoading, carregando => {
  if (!carregando) naEspera.splice(0).forEach(applyRealtimeUsage);
});

useEmitter(BUS_EVENTS.CRM_AI_USAGE_CREATED, applyRealtimeUsage);

onMounted(fetchUsage);
</script>

<template>
  <div class="flex flex-col w-full h-full overflow-auto bg-n-background">
    <header
      class="flex flex-col gap-4 px-4 py-4 border-b sm:px-8 sm:py-6 sm:flex-row sm:items-center sm:justify-between border-n-weak"
    >
      <div class="min-w-0">
        <div class="flex items-center gap-2 mb-2">
          <h1 class="m-0 text-xl font-semibold text-n-slate-12">
            {{ t('CRM_AI_USAGE.HEADER.TITLE') }}
          </h1>
          <span
            class="px-2 py-0.5 text-xs font-medium rounded-full bg-n-teal-3 text-n-teal-11"
          >
            {{ t('CRM_AI_USAGE.HEADER.LIVE') }}
          </span>
        </div>
        <p class="m-0 text-sm text-n-slate-11">
          {{ headerDescription }}
        </p>
      </div>

      <div class="flex flex-wrap items-center gap-3">
        <div
          class="flex items-center p-1 border rounded-lg border-n-weak bg-n-alpha-black2"
          role="group"
          :aria-label="t('CRM_AI_USAGE.PERIOD_LABEL')"
        >
          <button
            v-for="period in PERIODS"
            :key="period.key"
            type="button"
            :aria-pressed="selectedPeriodKey === period.key"
            class="h-11 px-4 text-sm rounded-md text-n-slate-11"
            :class="
              selectedPeriodKey === period.key
                ? 'bg-n-solid-1 dark:bg-n-solid-3 text-n-slate-12 shadow-sm'
                : 'hover:bg-n-alpha-2'
            "
            @click="selectedPeriodKey = period.key"
          >
            {{ t(`CRM_AI_USAGE.PERIOD.${period.key}`) }}
          </button>
        </div>
        <Button
          :label="t('CRM_AI_USAGE.ACTIONS.DOWNLOAD')"
          icon="i-lucide-download"
          slate
          faded
          sm
          class="min-h-11"
          :is-loading="isExporting"
          @click="exportCsv"
        />
      </div>
    </header>

    <div
      v-if="isLoading && !payload"
      class="flex flex-col items-center justify-center flex-1 gap-3 text-n-slate-11"
    >
      <Spinner />
      <span class="text-sm">{{ t('CRM_AI_USAGE.LOADING') }}</span>
    </div>

    <div
      v-else-if="loadError"
      class="flex flex-col items-center justify-center flex-1 gap-3 text-n-slate-11"
    >
      <span class="text-sm">{{ t('CRM_AI_USAGE.ERROR') }}</span>
      <Button :label="t('CRM_AI_USAGE.ACTIONS.RETRY')" sm @click="fetchUsage" />
    </div>

    <div v-else class="flex flex-col gap-4 p-4 sm:gap-6 sm:p-8">
      <p
        v-if="comValores && rateUnavailable"
        class="px-3 py-2 m-0 text-sm border rounded-lg border-n-amber-5 bg-n-amber-2 text-n-amber-11"
      >
        {{ t('CRM_AI_USAGE.RATE_UNAVAILABLE') }}
      </p>

      <div
        class="grid grid-cols-1 gap-4 sm:gap-6"
        :class="{ 'sm:grid-cols-2 xl:grid-cols-4': comValores }"
      >
        <div
          v-for="card in topCards"
          :key="card.key"
          class="p-4 border rounded-xl sm:p-6 border-n-weak bg-n-solid-1"
        >
          <ReportMetricCard
            :label="card.label"
            :value="card.value"
            :info-text="card.infoText"
          />
        </div>
      </div>

      <FraseIaVsHumano
        :since="reportPeriod.since"
        :until="reportPeriod.until"
      />

      <div class="grid grid-cols-1 gap-4 sm:gap-6 xl:grid-cols-2">
        <section
          class="p-4 border rounded-xl sm:p-6 border-n-weak bg-n-solid-1"
        >
          <h2 class="mb-4 text-sm font-medium text-n-slate-12">
            {{ resourceSectionLabel }}
          </h2>
          <p
            v-if="!hasResourceSpend && (comValores || !onUsCount)"
            class="m-0 text-sm text-n-slate-11"
          >
            {{ emptyLabel('RESOURCE') }}
          </p>
          <div
            v-if="hasResourceSpend"
            class="flex flex-col gap-3"
            data-test-id="resource-bars"
          >
            <div
              v-for="resource in resourceRows"
              :key="resource.resource"
              class="grid items-center grid-cols-[minmax(0,1fr)_auto] sm:grid-cols-[minmax(0,11rem)_minmax(0,1fr)_8.5rem] gap-x-3 gap-y-2"
            >
              <span class="text-sm truncate text-n-slate-11">
                {{ resource.resource }}
              </span>
              <div
                class="h-5 overflow-hidden rounded-md order-last col-span-2 sm:order-none sm:col-span-1 bg-n-alpha-black2"
                :aria-label="resource.resource"
              >
                <div
                  class="h-full rounded-md bg-n-blue-9"
                  :class="resource.widthClass"
                />
              </div>
              <span
                class="text-sm font-medium text-right whitespace-nowrap text-n-slate-12"
              >
                {{ resourceValue(resource) }}
              </span>
            </div>
          </div>
          <div
            v-if="onUsCount"
            data-por-nossa-conta
            class="grid grid-cols-[minmax(0,1fr)_auto] items-start gap-3"
            :class="{
              'mt-3 pt-3 sm:mt-4 sm:pt-4 border-t border-n-weak':
                hasResourceSpend || comValores,
            }"
          >
            <div class="flex flex-col gap-2">
              <span class="text-sm text-n-slate-12">
                {{ t('CRM_AI_USAGE.ON_US.LABEL') }}
              </span>
              <span class="text-sm text-n-slate-11">
                {{ t('CRM_AI_USAGE.ON_US.HINT') }}
              </span>
            </div>
            <span
              class="text-sm font-medium text-right whitespace-nowrap text-n-slate-12"
            >
              {{ onUsLabel }}
            </span>
          </div>
        </section>

        <section
          class="p-4 border rounded-xl sm:p-6 border-n-weak bg-n-solid-1"
        >
          <h2 class="mb-4 text-sm font-medium text-n-slate-12">
            {{ periodSeriesLabel }}
          </h2>
          <p v-if="!hasTimeSeries" class="m-0 text-sm text-n-slate-11">
            {{ emptyLabel('SERIES') }}
          </p>
          <div v-else class="h-64">
            <BarChart
              :data="weeklySpendChart"
              :height="232"
              :timeseries="selectedPeriodKey !== 'WEEK'"
              :aria-label="periodSeriesLabel"
            />
          </div>
        </section>
      </div>

      <section
        class="overflow-hidden border rounded-xl border-n-weak bg-n-solid-1"
      >
        <div class="flex flex-col gap-2 p-4 border-b sm:p-6 border-n-weak">
          <h2 class="m-0 text-sm font-medium text-n-slate-12">
            {{ t('CRM_AI_USAGE.SECTIONS.HISTORY') }}
          </h2>
          <p class="m-0 text-sm text-n-slate-11">
            {{ t('CRM_AI_USAGE.TABLE_NOTICE') }}
          </p>
        </div>
        <div class="overflow-x-auto">
          <table class="min-w-full text-sm">
            <thead class="bg-n-alpha-black2 text-n-slate-11">
              <tr>
                <th class="ps-4 pe-2 sm:px-6 py-3 font-medium text-left">
                  {{ t('CRM_AI_USAGE.TABLE.WHEN') }}
                </th>
                <th
                  class="px-2 last:pe-4 sm:px-6 sm:last:pe-6 py-3 font-medium text-left"
                >
                  {{ t('CRM_AI_USAGE.TABLE.RESOURCE') }}
                </th>
                <th
                  v-if="comValores"
                  class="ps-2 pe-4 sm:px-6 py-3 font-medium text-right"
                >
                  {{ t('CRM_AI_USAGE.TABLE.COST') }}
                </th>
              </tr>
            </thead>
            <tbody>
              <tr v-if="!historyRows.length">
                <td
                  :colspan="comValores ? 3 : 2"
                  class="px-4 sm:px-6 py-8 text-center text-n-slate-11"
                >
                  {{ t('CRM_AI_USAGE.EMPTY.HISTORY') }}
                </td>
              </tr>
              <tr
                v-for="row in historyRows"
                :key="row.id"
                class="border-t border-n-weak"
              >
                <td
                  class="ps-4 pe-2 sm:px-6 py-3 whitespace-nowrap text-n-slate-11"
                >
                  <span class="sm:hidden">
                    {{ formatDateTime(row.created_at, DATA_CURTA) }}
                  </span>
                  <span class="max-sm:hidden">
                    {{ formatDateTime(row.created_at) }}
                  </span>
                </td>
                <td
                  class="px-2 last:pe-4 sm:px-6 sm:last:pe-6 py-3 font-medium text-n-slate-12"
                >
                  {{ row.resource }}
                </td>
                <td
                  v-if="comValores"
                  class="ps-2 pe-4 sm:px-6 py-3 text-right sm:whitespace-nowrap"
                  :class="
                    row.por_nossa_conta || row.cost_usd == null
                      ? 'font-normal text-n-slate-11'
                      : 'font-medium text-n-slate-12 whitespace-nowrap'
                  "
                >
                  {{
                    row.por_nossa_conta
                      ? t('CRM_AI_USAGE.ON_US.LABEL')
                      : formatMoneyPayload(row)
                  }}
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </section>
    </div>
  </div>
</template>
