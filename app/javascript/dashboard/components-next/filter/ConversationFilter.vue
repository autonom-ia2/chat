<script setup>
import { useTemplateRef, onBeforeUnmount, computed, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useTrack } from 'dashboard/composables';
import { useStore } from 'dashboard/composables/store';
import { vOnClickOutside } from '@vueuse/components';
import { CONVERSATION_EVENTS } from 'dashboard/helper/AnalyticsHelper/events';
import { useConversationFilterContext } from './provider.js';
import { useSnakeCase } from 'dashboard/composables/useTransformKeys';

import Button from 'next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import { useJanelaDoFiltro } from './janelaDoFiltro';
import ConditionRow from './ConditionRow.vue';

const props = defineProps({
  isFolderView: {
    type: Boolean,
    default: false,
  },
  folderName: {
    type: String,
    default: '',
  },
});

const emit = defineEmits(['applyFilter', 'updateFolder', 'close']);
const { attributeFilterTypes } = useConversationFilterContext();

const filters = defineModel({
  type: Array,
  default: [],
});
const folderNameLocal = ref(props.folderName);

const DEFAULT_FILTER = {
  attributeKey: 'status',
  filterOperator: 'equal_to',
  values: [],
  queryOperator: 'and',
};

const { t } = useI18n();
const store = useStore();

const resetFilter = () => {
  filters.value = [{ ...DEFAULT_FILTER }];
};

const removeFilter = index => {
  if (filters.value.length === 1) {
    resetFilter();
  } else {
    filters.value.splice(index, 1);
  }
};

const {
  listaDeCondicoes,
  comFundo,
  classeDaJanela,
  classeDaLista,
  classeDoPe,
  classeDoAdicionar,
  classeDosBotoes,
} = useJanelaDoFiltro();
const conditionsRef = useTemplateRef('conditionsRef');

const addFilter = async () => {
  filters.value.push({ ...DEFAULT_FILTER });
  await nextTick();
  // Quando a lista rola, a linha nova aparece.
  conditionsRef.value?.at(-1)?.$el.scrollIntoView?.({ block: 'nearest' });
};

const isConditionsValid = () => {
  return conditionsRef.value.every(condition => condition.validate());
};

const updateSavedCustomViews = () => {
  if (isConditionsValid()) {
    emit('updateFolder', filters.value, folderNameLocal.value);
  }
};

function validateAndSubmit() {
  if (!isConditionsValid()) {
    return;
  }

  store.dispatch(
    'setConversationFilters',
    useSnakeCase(JSON.parse(JSON.stringify(filters.value)))
  );
  emit('applyFilter', filters.value);
  useTrack(CONVERSATION_EVENTS.APPLY_FILTER, {
    appliedFilters: filters.value.map(filter => ({
      key: filter.attributeKey,
      operator: filter.filterOperator,
      queryOperator: filter.queryOperator,
    })),
  });
}

const filterModalHeaderTitle = computed(() => {
  return !props.isFolderView
    ? t('FILTER.TITLE')
    : t('FILTER.EDIT_CUSTOM_FILTER');
});

onBeforeUnmount(() => emit('close'));
const outsideClickHandler = [
  () => emit('close'),
  {
    ignore: [
      '#toggleConversationFilterButton',
      '[data-guia-na-tela]',
      '[data-ligacao-na-frente]',
      '[data-dropdown-menu]',
    ],
  },
];
</script>

<template>
  <div>
    <div
      v-if="comFundo"
      data-fundo-do-filtro
      class="fixed inset-0 z-[60] bg-n-alpha-black2 backdrop-blur-[4px]"
      aria-hidden="true"
    />
    <div
      v-on-click-outside="outsideClickHandler"
      data-janela-de-filtro
      class="overflow-visible border border-n-weak bg-n-alpha-3 backdrop-blur-[100px] shadow-lg rounded-xl"
      :class="classeDaJanela"
    >
      <h3 class="text-base font-medium leading-6 text-n-slate-12">
        {{ filterModalHeaderTitle }}
      </h3>
      <div v-if="props.isFolderView">
        <div class="border-b border-n-weak pb-6">
          <Input
            v-model="folderNameLocal"
            :label="t('FILTER.FOLDER_LABEL')"
            :placeholder="t('FILTER.INPUT_PLACEHOLDER')"
          />
        </div>
      </div>
      <ul
        ref="listaDeCondicoes"
        class="grid gap-4 list-none min-w-0"
        :class="classeDaLista"
      >
        <template v-for="(filter, index) in filters" :key="filter.id">
          <ConditionRow
            v-if="index === 0"
            ref="conditionsRef"
            :key="`filter-${filter.attributeKey}-0`"
            v-model:attribute-key="filter.attributeKey"
            v-model:filter-operator="filter.filterOperator"
            v-model:values="filter.values"
            :filter-types="attributeFilterTypes"
            :show-query-operator="false"
            @remove="removeFilter(index)"
          />
          <ConditionRow
            v-else
            :key="`filter-${filter.attributeKey}-${index}`"
            ref="conditionsRef"
            v-model:attribute-key="filter.attributeKey"
            v-model:filter-operator="filter.filterOperator"
            v-model:query-operator="filters[index - 1].queryOperator"
            v-model:values="filter.values"
            show-query-operator
            :filter-types="attributeFilterTypes"
            @remove="removeFilter(index)"
          />
        </template>
      </ul>
      <div class="flex gap-2" :class="classeDoPe">
        <Button
          sm
          ghost
          blue
          class="flex-shrink-0"
          :class="classeDoAdicionar"
          @click="addFilter"
        >
          {{ $t('FILTER.ADD_NEW_FILTER') }}
        </Button>
        <div class="flex gap-3" :class="classeDosBotoes">
          <Button sm faded slate @click="resetFilter">
            {{ t('FILTER.CLEAR_BUTTON_LABEL') }}
          </Button>
          <Button
            v-if="isFolderView"
            sm
            solid
            blue
            :disabled="!folderNameLocal"
            @click="updateSavedCustomViews"
          >
            {{ t('FILTER.UPDATE_BUTTON_LABEL') }}
          </Button>
          <Button v-else sm solid blue @click="validateAndSubmit">
            {{ t('FILTER.SUBMIT_BUTTON_LABEL') }}
          </Button>
        </div>
      </div>
    </div>
  </div>
</template>
