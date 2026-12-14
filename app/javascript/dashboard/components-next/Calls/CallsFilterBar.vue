<script setup>
import { computed, ref } from 'vue';
import { OnClickOutside } from '@vueuse/components';
import { useWindowSize } from '@vueuse/core';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import DropdownMenu from 'dashboard/components-next/dropdown-menu/DropdownMenu.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';

const props = defineProps({
  // Null while a fetch is in flight so stale counts are never shown.
  totalCount: {
    type: Number,
    default: null,
  },
  agents: {
    type: Array,
    default: () => [],
  },
  inboxes: {
    type: Array,
    default: () => [],
  },
  // Self-scoped viewers only ever see their own calls, so the assignee filter
  // is meaningless for them — only admins get it.
  showAssignee: {
    type: Boolean,
    default: false,
  },
  // #3606 (P4): a conta tem agente de voz: "Atendidas pela agente de IA" fica à mão, ao lado de "Perdidas".
  comAgenteIa: {
    type: Boolean,
    default: false,
  },
  // #3890: com a faixa "Em ligação agora" acima, os filtros ganham o título "Histórico" (valem só para ele).
  titulo: {
    type: String,
    default: '',
  },
});

const activity = defineModel('activity', { type: String, default: null });
const assigneeId = defineModel('assigneeId', { type: Number, default: null });
const inboxId = defineModel('inboxId', { type: Number, default: null });

const { t } = useI18n();

const ACTIVITY_ICONS = {
  missed: 'i-lucide-phone-missed',
  no_reply: 'i-lucide-phone-outgoing',
  incoming: 'i-lucide-phone-incoming',
  outgoing: 'i-lucide-phone-outgoing',
  in_progress: 'i-lucide-phone-call',
  agente_ia: 'i-lucide-sparkles',
};

const OTHER_ACTIVITIES = ['incoming', 'outgoing', 'in_progress'];

// A single open-menu identifier keeps the three dropdowns mutually exclusive:
// opening one closes the others without any cross-wiring.
const openMenu = ref(null); // 'activity' | 'assignee' | 'more' | null

const toggleMenu = name => {
  openMenu.value = openMenu.value === name ? null : name;
};

// Each dropdown wrapper closes itself on outside clicks. The guard keeps the
// other two wrappers (which the click is also outside of) from closing a
// menu the user is interacting with.
const closeOnOutside = name => {
  if (openMenu.value === name) openMenu.value = null;
};

const activityLabel = value =>
  value === 'agente_ia'
    ? t('LIGACAO_NO_PAINEL.PAGINA.FILTRO_AGENTE_IA')
    : t(`CALLS_PAGE.FILTERS.${value.toUpperCase()}`);

const activeChipLabel = computed(() => {
  const label = activityLabel(activity.value);
  return props.totalCount === null ? label : `${label} (${props.totalCount})`;
});

const baseActivities = computed(() =>
  props.comAgenteIa
    ? ['missed', 'no_reply', 'agente_ia']
    : ['missed', 'no_reply']
);
const inactiveChips = computed(() =>
  baseActivities.value.filter(value => value !== activity.value)
);

const otherActivityItems = computed(() =>
  OTHER_ACTIVITIES.map(value => ({
    label: activityLabel(value),
    value,
    action: 'filter',
    icon: ACTIVITY_ICONS[value],
    isSelected: activity.value === value,
  }))
);

const assigneeItems = computed(() => [
  {
    label: t('CALLS_PAGE.FILTERS.ALL_ASSIGNEES'),
    value: null,
    action: 'filter',
    isSelected: !assigneeId.value,
  },
  ...props.agents.map(agent => ({
    label: agent.name,
    value: agent.id,
    action: 'filter',
    thumbnail: { name: agent.name, src: agent.thumbnail },
    isSelected: assigneeId.value === agent.id,
  })),
]);

const moreFiltersSections = computed(() => [
  {
    title: t('CALLS_PAGE.FILTERS.INBOX'),
    items: [
      {
        label: t('CALLS_PAGE.FILTERS.ALL_INBOXES'),
        value: null,
        action: 'inbox',
        isSelected: !inboxId.value,
      },
      ...props.inboxes.map(inbox => ({
        label: inbox.name,
        value: inbox.id,
        action: 'inbox',
        isSelected: inboxId.value === inbox.id,
      })),
    ],
  },
]);

const selectedAssignee = computed(
  () => props.agents.find(agent => agent.id === assigneeId.value) || null
);

const selectedAssigneeLabel = computed(
  () => selectedAssignee.value?.name || t('CALLS_PAGE.FILTERS.ASSIGNEE')
);

const isOtherActivitySelected = computed(() =>
  OTHER_ACTIVITIES.includes(activity.value)
);

const hasMoreFilters = computed(() => Boolean(inboxId.value));

const setActivity = value => {
  openMenu.value = null;
  activity.value = value;
};

const setAssignee = ({ value }) => {
  openMenu.value = null;
  assigneeId.value = value;
};

const applyMoreFilter = ({ action, value }) => {
  openMenu.value = null;
  if (action === 'inbox') inboxId.value = value;
};

const totalLabel = computed(() =>
  props.totalCount === null
    ? t('LIGACAO_NO_PAINEL.PAGINA.TODAS')
    : t('LIGACAO_NO_PAINEL.PAGINA.TODAS_CONTAGEM', { count: props.totalCount })
);

// #3890 (decisão 7): no celular, os filtros viram um botão "Filtrar" que abre uma gaveta com as três escolhas.
const { width } = useWindowSize();
const celular = computed(() => width.value < 768);
const gavetaAberta = ref(false);
const TODAS = '';
const txFiltro = chave => t(`LIGACAO_NO_PAINEL.ESCUTA.${chave}`);

const opcoesDeAtividade = computed(() => [
  { value: TODAS, label: t('LIGACAO_NO_PAINEL.PAGINA.TODAS') },
  ...[...baseActivities.value, ...OTHER_ACTIVITIES].map(value => ({
    value,
    label: activityLabel(value),
  })),
]);
const opcoesDeCaixa = computed(() => [
  { value: TODAS, label: txFiltro('FILTRO_TODAS_CAIXAS') },
  ...props.inboxes.map(inbox => ({ value: inbox.id, label: inbox.name })),
]);
const opcoesDePessoa = computed(() => [
  { value: TODAS, label: txFiltro('FILTRO_QUALQUER_PESSOA') },
  ...props.agents.map(agent => ({ value: agent.id, label: agent.name })),
]);

// A gaveta fala '' para "todas"; os filtros da página, null.
const naGaveta = modelo =>
  computed({
    get: () => modelo.value ?? TODAS,
    set: valor => {
      modelo.value = valor === TODAS ? null : valor;
    },
  });
const atividadeNaGaveta = naGaveta(activity);
const caixaNaGaveta = naGaveta(inboxId);
const pessoaNaGaveta = naGaveta(assigneeId);

const filtrosLigados = computed(
  () =>
    [
      activity.value,
      inboxId.value,
      props.showAssignee && assigneeId.value,
    ].filter(Boolean).length
);
</script>

<template>
  <div
    :class="
      celular
        ? 'flex flex-col gap-3'
        : 'flex flex-wrap items-center justify-between gap-3'
    "
  >
    <!-- Celular: um botão "Filtrar" e a gaveta com as escolhas -->
    <template v-if="celular">
      <div class="flex items-center gap-3">
        <!-- com um filtro escolhido, o nome dele fica no lugar do título: o filtro não some de vista -->
        <span
          v-if="titulo && !activity"
          class="text-sm font-medium text-n-slate-12 flex-1 min-w-0 truncate"
        >
          {{ titulo }}
        </span>
        <span
          v-else
          class="text-heading-3 text-n-slate-11 flex-1 min-w-0 truncate"
        >
          {{ activity ? activeChipLabel : totalLabel }}
        </span>
        <Button
          variant="outline"
          :color="filtrosLigados ? 'blue' : 'slate'"
          icon="i-lucide-sliders-horizontal"
          class="!h-11 !px-3 shrink-0"
          :aria-expanded="gavetaAberta ? 'true' : 'false'"
          aria-controls="gaveta-dos-filtros"
          @click="gavetaAberta = !gavetaAberta"
        >
          {{ txFiltro('FILTRAR') }}
          <span
            v-if="filtrosLigados"
            class="px-1.5 rounded-md text-label-small bg-n-blue-3 text-n-blue-11 tabular-nums"
          >
            {{ filtrosLigados }}
          </span>
        </Button>
      </div>
      <div
        v-if="gavetaAberta"
        id="gaveta-dos-filtros"
        role="group"
        :aria-label="txFiltro('FILTRAR_TITULO')"
        class="flex flex-col gap-3 p-3 rounded-xl bg-n-solid-2 outline outline-1 outline-n-weak"
      >
        <div class="flex flex-col gap-1 text-sm text-n-slate-12">
          <span>{{ txFiltro('FILTRO_LIGACOES') }}</span>
          <ChoiceSelect
            v-model="atividadeNaGaveta"
            :options="opcoesDeAtividade"
            :aria-label="txFiltro('FILTRO_LIGACOES')"
            variante="campo"
          />
        </div>
        <div class="flex flex-col gap-1 text-sm text-n-slate-12">
          <span>{{ txFiltro('FILTRO_CAIXA') }}</span>
          <ChoiceSelect
            v-model="caixaNaGaveta"
            :options="opcoesDeCaixa"
            :aria-label="txFiltro('FILTRO_CAIXA')"
            variante="campo"
          />
        </div>
        <div
          v-if="showAssignee"
          class="flex flex-col gap-1 text-sm text-n-slate-12"
        >
          <span>{{ txFiltro('FILTRO_PESSOA') }}</span>
          <ChoiceSelect
            v-model="pessoaNaGaveta"
            :options="opcoesDePessoa"
            :aria-label="txFiltro('FILTRO_PESSOA')"
            variante="campo"
          />
        </div>
        <Button
          :label="txFiltro('PRONTO')"
          color="slate"
          class="!h-11"
          @click="gavetaAberta = false"
        />
      </div>
    </template>
    <!-- Computador, com a faixa "Em ligação agora" acima: "Histórico" e as mesmas três escolhas do celular, numa linha -->
    <div v-else-if="titulo" class="flex flex-wrap items-center gap-2">
      <span class="text-sm font-medium text-n-slate-12 shrink-0 me-2">
        {{ titulo }}
      </span>
      <ChoiceSelect
        v-model="atividadeNaGaveta"
        :options="opcoesDeAtividade"
        :aria-label="txFiltro('FILTRO_LIGACOES')"
        compact
        fit-selected
      />
      <ChoiceSelect
        v-model="caixaNaGaveta"
        :options="opcoesDeCaixa"
        :aria-label="txFiltro('FILTRO_CAIXA')"
        compact
        fit-selected
      />
      <ChoiceSelect
        v-if="showAssignee"
        v-model="pessoaNaGaveta"
        :options="opcoesDePessoa"
        :aria-label="txFiltro('FILTRO_PESSOA')"
        compact
        fit-selected
      />
      <span
        v-if="totalCount !== null"
        class="text-sm text-n-slate-11 tabular-nums ms-1"
      >
        {{
          t(
            'LIGACAO_NO_PAINEL.ESCUTA.CONTAGEM',
            { count: totalCount },
            totalCount
          )
        }}
      </span>
    </div>
    <template v-else>
      <div class="flex flex-wrap items-center gap-2">
        <span v-if="!activity" class="text-heading-3 text-n-slate-11 shrink-0">
          {{ totalLabel }}
        </span>
        <Button
          v-else
          variant="outline"
          color="blue"
          size="sm"
          :icon="ACTIVITY_ICONS[activity]"
          class="shrink-0 !h-7 !px-2"
          @click="setActivity(null)"
        >
          {{ activeChipLabel }}
          <Icon icon="i-lucide-x" />
        </Button>
        <div class="w-px h-3.5 mx-1 bg-n-strong shrink-0" />
        <Button
          v-for="chip in inactiveChips"
          :key="chip"
          variant="outline"
          color="slate"
          size="sm"
          :icon="ACTIVITY_ICONS[chip]"
          class="shrink-0 text-n-slate-11 !h-7 !px-2"
          @click="setActivity(chip)"
        >
          <!-- #3606: no celular, o filtro da agente cabe na linha dos outros. -->
          <template v-if="chip === 'agente_ia'">
            <span class="sm:hidden">
              {{ t('LIGACAO_NO_PAINEL.PAGINA.FILTRO_AGENTE_IA_CURTO') }}
            </span>
            <span class="hidden sm:inline">{{ activityLabel(chip) }}</span>
          </template>
          <template v-else>{{ activityLabel(chip) }}</template>
        </Button>
        <OnClickOutside
          class="relative shrink-0"
          @trigger="closeOnOutside('activity')"
        >
          <Button
            variant="outline"
            color="slate"
            size="sm"
            icon="i-lucide-phone"
            class="!h-7 !px-2"
            :class="
              isOtherActivitySelected ? 'text-n-slate-12' : 'text-n-slate-11'
            "
            @click="toggleMenu('activity')"
          >
            {{ t('CALLS_PAGE.FILTERS.OTHER_ACTIVITY') }}
            <Icon icon="i-lucide-chevron-down" class="text-n-slate-11" />
          </Button>
          <DropdownMenu
            v-if="openMenu === 'activity'"
            :menu-items="otherActivityItems"
            class="mt-1 start-0 top-full w-44"
            @action="setActivity($event.value)"
          />
        </OnClickOutside>
      </div>
      <div class="flex items-center gap-2 shrink-0">
        <OnClickOutside
          v-if="showAssignee"
          class="relative"
          @trigger="closeOnOutside('assignee')"
        >
          <Button
            variant="outline"
            color="slate"
            size="sm"
            icon="i-woot-empty-assignee"
            class="max-w-52 !h-7 !px-2"
            :class="assigneeId ? 'text-n-slate-12' : 'text-n-slate-11'"
            @click="toggleMenu('assignee')"
          >
            <template v-if="selectedAssignee" #icon>
              <Avatar
                :src="selectedAssignee.thumbnail"
                :name="selectedAssignee.name"
                :size="16"
                rounded-full
              />
            </template>
            <span class="truncate">{{ selectedAssigneeLabel }}</span>
            <Icon
              icon="i-lucide-chevron-down"
              class="text-n-slate-11 shrink-0"
            />
          </Button>
          <DropdownMenu
            v-if="openMenu === 'assignee'"
            :menu-items="assigneeItems"
            show-search
            class="mt-1 end-0 top-full w-56 max-h-72"
            @action="setAssignee"
          />
        </OnClickOutside>
        <OnClickOutside class="relative" @trigger="closeOnOutside('more')">
          <Button
            variant="outline"
            size="sm"
            icon="i-lucide-list-filter"
            class="!h-7 !px-2"
            :color="hasMoreFilters ? 'blue' : 'slate'"
            :class="hasMoreFilters ? '' : 'text-n-slate-11'"
            @click="toggleMenu('more')"
          >
            {{ t('CALLS_PAGE.FILTERS.MORE_FILTERS') }}
            <Icon
              icon="i-lucide-chevron-down"
              :class="hasMoreFilters ? '' : 'text-n-slate-11'"
            />
          </Button>
          <DropdownMenu
            v-if="openMenu === 'more'"
            :menu-sections="moreFiltersSections"
            class="mt-1 end-0 top-full w-56 max-h-80"
            @action="applyMoreFilter"
          />
        </OnClickOutside>
      </div>
    </template>
  </div>
</template>
