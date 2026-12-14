<script setup>
import { computed, ref, watch, onBeforeUnmount, onMounted } from 'vue';
import {
  until,
  useDocumentVisibility,
  useIntervalFn,
  useNow,
  useWindowSize,
} from '@vueuse/core';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { isVoiceCallEnabled } from 'dashboard/helper/inbox';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { useCallHistoryStore } from 'dashboard/stores/callHistory';
import { useEscutaStore } from 'dashboard/stores/escuta';
import { useLigacoesWahaStore } from 'dashboard/stores/ligacoesWaha';
import { useCallsStore } from 'dashboard/stores/calls';

import CallListItem from 'dashboard/components-next/Calls/CallListItem.vue';
import CallsEmptyState from 'dashboard/components-next/Calls/CallsEmptyState.vue';
import CallsFilterBar from 'dashboard/components-next/Calls/CallsFilterBar.vue';
import GravacaoNaLinha from 'dashboard/components-next/Calls/GravacaoNaLinha.vue';
import FaixaDoResumo from 'dashboard/components-next/Calls/FaixaDoResumo.vue';
import FaixaAgora from 'dashboard/components-next/Calls/escuta/FaixaAgora.vue';
import { problemaDaChaveNaLista } from 'dashboard/components-next/conversa-canal/ligacao/ligacao';
import { CALL_ACTIVITY_PARAMS } from 'dashboard/components-next/Calls/constants';
import PaginationFooter from 'dashboard/components-next/pagination/PaginationFooter.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

const RESULTS_PER_PAGE = 25;

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const store = useStore();
const callHistoryStore = useCallHistoryStore();

const inboxes = useMapGetter('inboxes/getInboxes');
const accountId = useMapGetter('getCurrentAccountId');
const currentUserId = useMapGetter('getCurrentUserID');
const agents = useMapGetter('agents/getVerifiedAgents');
const isFeatureEnabledonAccount = useMapGetter(
  'accounts/isFeatureEnabledonAccount'
);

// CallFinder scopes non-admins to their own accepted calls, so the assignee
// filter is only meaningful for admins; everyone else defaults to themselves.
const { isAdmin } = useAdmin();

const voiceInboxes = computed(() => inboxes.value.filter(isVoiceCallEnabled));

// #3890: a caixa de WhatsApp com as ligações pelo painel (WAHA, um canal API) também abre a página: é nela que fica
// "Em ligação agora".
const comLigacoesWaha = computed(() =>
  inboxes.value.some(
    inbox =>
      inbox.waha_ligacoes_na_conta ||
      // a caixa do Híbrido atende pelo mesmo motor (Waha::Ligacoes::Caixa.de_ligacao?)
      (inbox.whatsapp_hibrido &&
        isFeatureEnabledonAccount.value(accountId.value, 'ligacoes_no_painel'))
  )
);

const isVoiceEnabled = computed(
  () =>
    (isFeatureEnabledonAccount.value(
      accountId.value,
      FEATURE_FLAGS.CHANNEL_VOICE
    ) &&
      voiceInboxes.value.length > 0) ||
    comLigacoesWaha.value
);

// #3606 (P4): com a agente de voz ligada na conta, o filtro das ligações que ela atendeu fica à vista.
const comAgenteIa = computed(() =>
  isFeatureEnabledonAccount.value(accountId.value, FEATURE_FLAGS.AGENTE_DE_VOZ)
);

const calls = computed(() => callHistoryStore.records);
// #3508: o resumo das ligações parado pela chave da OpenAI da conta vira uma faixa só, no topo.
const problemaDaChave = computed(() => problemaDaChaveNaLista(calls.value));
const meta = computed(() => callHistoryStore.meta);
const isFetching = computed(() => callHistoryStore.uiFlags.isFetching);
const accountUiFlags = useMapGetter('accounts/getUIFlags');

const isInitializing = ref(true);

// Filters are seeded from the URL so a shared link restores the same view.
const activity = ref(
  CALL_ACTIVITY_PARAMS[route.query.activity] ? route.query.activity : null
);

const assigneeId = ref(
  isAdmin.value ? Number(route.query.assignee_id) || null : currentUserId.value
);
const inboxId = ref(Number(route.query.inbox_id) || null);
const currentPage = ref(Number(route.query.page) || 1);

const syncFiltersToUrl = () => {
  router.replace({
    query: {
      ...(activity.value && { activity: activity.value }),
      ...(isAdmin.value &&
        assigneeId.value && { assignee_id: assigneeId.value }),
      ...(inboxId.value && { inbox_id: inboxId.value }),
      ...(currentPage.value > 1 && { page: currentPage.value }),
    },
  });
};

const fetchCalls = async () => {
  syncFiltersToUrl();
  try {
    await callHistoryStore.fetchCalls({
      page: currentPage.value,
      ...(CALL_ACTIVITY_PARAMS[activity.value] || {}),
      ...(assigneeId.value ? { agent_id: assigneeId.value } : {}),
      ...(inboxId.value ? { inbox_id: inboxId.value } : {}),
    });
  } catch (error) {
    useAlert(error.message);
  }
};

watch([activity, assigneeId, inboxId], () => {
  currentPage.value = 1;
  fetchCalls();
});

// #3890: "Em ligação agora", para quem pode ouvir. Atualiza a cada 10 s com a aba à vista; quem entra e sai de ouvir
// chega na hora pelo aviso voice_call.ouvintes.
const escuta = useEscutaStore();
// O player fica por cima da lista: o fim da página ganha a altura dele, para o Ouvir da última linha não ficar coberto.
const espacoDoPlayer = computed(() => {
  if (!escuta.ativo) return '';
  return escuta.aberto ? 'pb-[34rem]' : 'pb-24';
});
const ligacoesWaha = useLigacoesWahaStore();
const chamadas = useCallsStore();
// Ouvir pararia a ligação da própria pessoa, seja do WhatsApp pelo painel, seja da API oficial ou do Twilio.
const emLigacao = computed(
  () => Boolean(ligacoesWaha.emCurso) || chamadas.hasActiveCall
);
const agoraMs = useNow({ interval: 1000 });
const { width } = useWindowSize();
const celular = computed(() => width.value < 768);
const visibilidade = useDocumentVisibility();
const ATUALIZAR_A_FAIXA_MS = 10000;
// Sem a chave a faixa nem aparece: não há o que atualizar. Enquanto o servidor não respondeu (a rede falhou no
// primeiro pedido), tenta de novo, para a faixa não sumir de vez nesta visita.
const faixaVale = () => escuta.agora.podeOuvir || !escuta.agora.respondeu;
const { resume: atualizarAFaixa } = useIntervalFn(
  () => {
    if (visibilidade.value === 'visible' && faixaVale()) escuta.carregarAgora();
  },
  ATUALIZAR_A_FAIXA_MS,
  { immediate: false }
);
watch(visibilidade, estado => {
  if (estado === 'visible' && faixaVale()) escuta.carregarAgora();
});
const comFaixa = computed(
  () => escuta.agora.podeOuvir && escuta.agora.ligacoes.length > 0
);

const onPageChange = page => {
  currentPage.value = page;
  fetchCalls();
};

// A página pode sair antes de terminar de carregar: aí a atualização da faixa não começa.
let saiu = false;
onBeforeUnmount(() => {
  saiu = true;
});

onMounted(async () => {
  try {
    await Promise.all([
      store.dispatch('inboxes/get'),
      until(() => accountUiFlags.value.isFetchingItem).toBe(false),
    ]);
    if (saiu || !isVoiceEnabled.value) return;
    // Admins filter by agent; everyone reads in the summary notice whom to ask (#3508).
    store.dispatch('agents/get');
    escuta.carregarAgora();
    atualizarAFaixa();
    await fetchCalls();
  } finally {
    isInitializing.value = false;
  }
});
</script>

<template>
  <div
    v-if="isInitializing"
    class="flex items-center justify-center w-full h-full bg-n-surface-1"
  >
    <Spinner :size="24" />
  </div>
  <CallsEmptyState v-else-if="!isVoiceEnabled" />
  <section
    v-else
    class="flex flex-col w-full h-full overflow-hidden bg-n-surface-1"
  >
    <header class="shrink-0">
      <div class="w-full pt-6" :class="celular ? 'px-4' : 'px-6'">
        <h1 class="text-xl font-medium text-n-slate-12">
          {{ t('LIGACAO_NO_PAINEL.PAGINA.TITULO') }}
        </h1>
      </div>
    </header>
    <main
      class="flex-1 overflow-y-auto"
      :class="[celular ? 'px-4' : 'px-6', espacoDoPlayer]"
    >
      <!-- #3890: o que está acontecendo agora vem antes dos filtros, que valem só para o histórico -->
      <FaixaAgora
        v-if="comFaixa"
        :ligacoes="escuta.agora.ligacoes"
        :maximo="escuta.agora.maximo"
        :ouvindo-id="escuta.ouvindoId"
        :player-aberto="escuta.aberto"
        :em-ligacao="emLigacao"
        :eu="currentUserId"
        :agora="agoraMs.getTime()"
        :celular="celular"
        @ouvir="escuta.ouvir($event)"
        @abrir="escuta.abrir()"
      />
      <CallsFilterBar
        v-model:activity="activity"
        v-model:assignee-id="assigneeId"
        v-model:inbox-id="inboxId"
        class="pb-4 border-b border-n-weak"
        :class="comFaixa ? 'pt-4' : 'mt-5'"
        :total-count="isFetching ? null : meta.count"
        :agents="agents"
        :inboxes="voiceInboxes"
        :show-assignee="isAdmin"
        :com-agente-ia="comAgenteIa"
        :titulo="comFaixa ? t('LIGACAO_NO_PAINEL.ESCUTA.HISTORICO') : ''"
      />
      <FaixaDoResumo
        v-if="problemaDaChave && !isFetching"
        :estado="problemaDaChave"
      />
      <div class="w-full">
        <div v-if="isFetching" class="flex items-center justify-center py-16">
          <Spinner :size="24" />
        </div>
        <div
          v-else-if="!calls.length"
          class="flex items-center justify-center py-16"
        >
          <span class="text-base text-n-slate-11">
            {{ t('LIGACAO_NO_PAINEL.PAGINA.NENHUMA') }}
          </span>
        </div>
        <template v-else>
          <CallListItem v-for="call in calls" :key="call.id" :call="call">
            <GravacaoNaLinha :call="call" />
          </CallListItem>
        </template>
      </div>
    </main>
    <footer v-if="calls.length" class="sticky bottom-0 shrink-0">
      <PaginationFooter
        :current-page="currentPage"
        :total-items="meta.count"
        :items-per-page="RESULTS_PER_PAGE"
        @update:current-page="onPageChange"
      />
    </footer>
  </section>
</template>
