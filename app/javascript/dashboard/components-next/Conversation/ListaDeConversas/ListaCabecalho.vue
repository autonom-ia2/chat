<script setup>
// #2202 — o topo da lista com a chave lista_quem_espera: o título e dois botões com
// palavra, também no celular. "Recentes ▾" troca a ordem (3 opções; quem tinha outra
// guardada continua nela, com o nome dela no botão). "Filtrar ▾" troca o status num
// toque (Abertas, Resolvidas, Adiadas) ou abre o filtro avançado de hoje ("Mais
// filtros…"). Escolha única pelo ChoiceSelect do fork, nunca <select>.
// Com filtro avançado, pasta salva, escopo de contato ou filtro do link, o ChatList
// continua usando o ChatListHeader de sempre.
// #3901 — o "Filtrar ▾" ganha a seção "Última mensagem" (Qualquer dia, Hoje, 7 e 30 dias,
// Escolher as datas…), com um ✓ por seção e o selo "1" quando o período está ligado. Quem
// guarda e aplica o período é o ChatList.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'dashboard/composables/store';
import { useUISettings } from 'dashboard/composables/useUISettings';
import wootConstants from 'dashboard/constants/globals';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import {
  PERIODO,
  periodoLigado,
  periodoPersonalizado,
} from 'dashboard/helper/periodoDaUltimaMensagem';

const props = defineProps({
  pageTitle: { type: String, required: true },
  activeStatus: { type: String, required: true },
  activeSortBy: { type: String, required: true },
  isOnExpandedLayout: { type: Boolean, default: false },
  // #3901: 'qualquer', 'hoje', '7', '30' ou { de, ate } (datas escolhidas).
  periodo: { type: [String, Object], default: PERIODO.QUALQUER },
  // #3901: a primeira conversa da lista está parada há mais de 30 dias; a linha de ajuda oferece os últimos 30 dias.
  temParadaNoTopo: { type: Boolean, default: false },
});

const emit = defineEmits([
  'basicFilterChange',
  'filtersModal',
  'periodo',
  'escolherDatas',
  'verUltimos30Dias',
]);

const { t } = useI18n();
const store = useStore();
const { uiSettings, updateUISettings } = useUISettings();
const { STATUS_TYPE, SORT_BY_TYPE } = wootConstants;
const MAIS_FILTROS = 'mais_filtros';
const ESCOLHER_DATAS = 'escolher_datas';
const filtrar = ref(null);
// O menu do Filtrar inteiro (Mostrar, Última mensagem e Mais filtros…) sem rolar, em tela de notebook.
const ALTURA_DO_FILTRAR = 560;

const ORDENS = [
  { value: SORT_BY_TYPE.LAST_ACTIVITY_AT_DESC, chave: 'RECENTES' },
  { value: SORT_BY_TYPE.WAITING_SINCE_ASC, chave: 'ESPERA' },
  { value: SORT_BY_TYPE.LAST_ACTIVITY_AT_ASC, chave: 'ANTIGAS' },
];

const opcoesDeOrdem = computed(() => {
  const lista = ORDENS.map(({ value, chave }) => ({
    value,
    label: t(`LISTA_DE_CONVERSAS.CABECALHO.${chave}`),
    shortLabel: t(`LISTA_DE_CONVERSAS.CABECALHO.${chave}_CURTO`),
  }));
  if (lista.some(opcao => opcao.value === props.activeSortBy)) return lista;
  // Ordem guardada de antes (ex.: Prioridade): continua valendo, com o nome dela.
  const nome = t(`CHAT_LIST.SORT_ORDER_ITEMS.${props.activeSortBy}.TEXT`);
  return [...lista, { value: props.activeSortBy, label: nome }];
});

const STATUS = [
  { value: STATUS_TYPE.OPEN, chave: 'ABERTAS' },
  { value: STATUS_TYPE.RESOLVED, chave: 'RESOLVIDAS' },
  { value: STATUS_TYPE.SNOOZED, chave: 'ADIADAS' },
];
const PERIODOS = [
  { value: PERIODO.QUALQUER, chave: 'QUALQUER_DIA' },
  { value: PERIODO.HOJE, chave: 'HOJE' },
  { value: PERIODO.SETE, chave: 'SETE_DIAS' },
  { value: PERIODO.TRINTA, chave: 'TRINTA_DIAS' },
  { value: ESCOLHER_DATAS, chave: 'ESCOLHER_DATAS' },
];
const VALORES_DE_PERIODO = PERIODOS.map(({ value }) => value);
const gruposDoFiltro = computed(() => {
  const curto = t('LISTA_DE_CONVERSAS.CABECALHO.FILTRAR');
  const opcao = (value, rotulo) => ({
    value,
    label: rotulo,
    shortLabel: curto,
  });
  return [
    {
      label: t('LISTA_DE_CONVERSAS.CABECALHO.MOSTRAR'),
      options: STATUS.map(({ value, chave }) =>
        opcao(value, t(`LISTA_DE_CONVERSAS.CABECALHO.${chave}`))
      ),
    },
    {
      label: t('LISTA_DE_CONVERSAS.PERIODO.TITULO'),
      options: PERIODOS.map(({ value, chave }) =>
        opcao(value, t(`LISTA_DE_CONVERSAS.PERIODO.${chave}`))
      ),
    },
    {
      label: '',
      options: [
        opcao(MAIS_FILTROS, t('LISTA_DE_CONVERSAS.CABECALHO.MAIS_FILTROS')),
      ],
    },
  ];
});
// O ✓ da seção "Última mensagem": datas escolhidas marcam "Escolher as datas…".
const periodoMarcado = computed(() =>
  periodoPersonalizado(props.periodo) ? ESCOLHER_DATAS : props.periodo
);
// O selo conta os filtros ligados que têm chip: status fora das abertas e período.
const filtrosLigados = computed(
  () =>
    Number(props.activeStatus !== STATUS_TYPE.OPEN) +
    Number(periodoLigado(props.periodo))
);

// O botão mostra "Filtrar" sempre; o status fora da lista (ex.: Pendentes, Todas,
// guardado de antes) também mostra "Filtrar".
const statusNoBotao = computed(() =>
  STATUS.some(item => item.value === props.activeStatus)
    ? props.activeStatus
    : ''
);

const guardar = (tipo, valor) => {
  const atual = uiSettings.value.conversations_filter_by || {};
  updateUISettings({
    conversations_filter_by: {
      ...atual,
      status: tipo === 'status' ? valor : atual.status || props.activeStatus,
      order_by: tipo === 'sort' ? valor : atual.order_by || props.activeSortBy,
    },
  });
};

const mudarOrdem = valor => {
  if (valor === props.activeSortBy) return;
  emit('basicFilterChange', valor, 'sort');
  store.dispatch('setChatSortFilter', valor);
  guardar('sort', valor);
};

const mudarStatus = valor => {
  if (valor === MAIS_FILTROS) {
    emit('filtersModal');
    return;
  }
  if (valor === ESCOLHER_DATAS) {
    emit('escolherDatas');
    return;
  }
  if (VALORES_DE_PERIODO.includes(valor)) {
    if (valor !== props.periodo) emit('periodo', valor);
    return;
  }
  if (valor === props.activeStatus) return;
  emit('basicFilterChange', valor, 'status');
  store.dispatch('setChatStatusFilter', valor);
  guardar('status', valor);
};

const voltarParaAbertas = () => mudarStatus(STATUS_TYPE.OPEN);

// "Voltar" do calendário volta ao menu do Filtrar, aberto.
const abrirFiltrar = () => filtrar.value?.abrir();

defineExpose({ voltarParaAbertas, abrirFiltrar });
</script>

<template>
  <div class="flex flex-col gap-1 px-3 pt-2 pb-2" data-lista-cabecalho>
    <div class="flex items-center gap-1.5 min-h-11">
      <h1
        class="flex-1 min-w-0 m-0 text-base font-semibold truncate text-n-slate-12"
        :title="pageTitle"
      >
        {{ pageTitle }}
      </h1>
      <ChoiceSelect
        :model-value="activeSortBy"
        :options="opcoesDeOrdem"
        :aria-label="t('LISTA_DE_CONVERSAS.CABECALHO.ORDEM')"
        compact
        fit-selected
        class="flex-shrink-0"
        data-botao-ordem
        data-guia="conversations-sort-status"
        @update:model-value="mudarOrdem"
      />
      <div class="relative flex-shrink-0">
        <ChoiceSelect
          ref="filtrar"
          :model-value="statusNoBotao"
          :groups="gruposDoFiltro"
          :marcadas="[periodoMarcado]"
          :selo="filtrosLigados ? String(filtrosLigados) : ''"
          :altura-maxima="ALTURA_DO_FILTRAR"
          :placeholder="t('LISTA_DE_CONVERSAS.CABECALHO.FILTRAR')"
          :aria-label="
            filtrosLigados
              ? t(
                  'LISTA_DE_CONVERSAS.CABECALHO.FILTRAR_ARIA_LIGADO',
                  { n: filtrosLigados },
                  filtrosLigados
                )
              : t('LISTA_DE_CONVERSAS.CABECALHO.FILTRAR_ARIA')
          "
          compact
          fit-selected
          data-botao-filtrar
          data-guia="conversations-advanced-filter"
          @update:model-value="mudarStatus"
        />
        <div
          id="conversationFilterTeleportTarget"
          class="absolute z-50 mt-2 has-[[data-fundo-do-filtro]]:z-[60]"
          :class="{ 'ltr:right-0 rtl:left-0': isOnExpandedLayout }"
        />
      </div>
    </div>
    <p
      v-if="activeSortBy === 'waiting_since_asc'"
      class="m-0 text-xs text-n-slate-11"
      data-ajuda-da-ordem
    >
      {{ t('LISTA_DE_CONVERSAS.CABECALHO.AJUDA_ESPERA') }}
      <button
        v-if="temParadaNoTopo"
        type="button"
        class="relative block p-0 mb-1.5 text-xs bg-transparent border-0 underline w-fit underline-offset-2 text-n-blue-11 hover:text-n-blue-12 after:absolute after:-inset-x-1 after:-inset-y-3.5 after:content-['']"
        data-ver-ultimos-30-dias
        @click="emit('verUltimos30Dias')"
      >
        {{ t('LISTA_DE_CONVERSAS.CABECALHO.VER_ULTIMOS_30_DIAS') }}
      </button>
    </p>
  </div>
</template>
