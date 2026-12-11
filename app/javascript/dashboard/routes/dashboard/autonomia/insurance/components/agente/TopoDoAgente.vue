<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import CanaisHeroi from 'dashboard/routes/dashboard/settings/inbox/canais/CanaisHeroi.vue';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import { useAgenteDaCotacao } from './useAgenteDaCotacao';

// #3704 — o topo da página Cotação quando a aba é o Agente de Cotação, no desenho da casa (o mesmo topo escuro de
// Canais): o estado do agente numa frase, a corretora, onde ele atende e o selo. Quando a leitura falha, o problema
// vem no topo, com o passo que resolve (abrir de novo; na segunda vez, o suporte).
const { t } = useI18n();
const route = useRoute();
const NS = 'INSURANCE.AGENTE_NOVO';
const { agente, estado, falhas, produtos, canais, carregar } =
  useAgenteDaCotacao();

const nome = computed(() => agente.value?.name || '');
const corretora = computed(
  () => agente.value?.cotacao?.nome_corretora?.trim() || ''
);
const canal = computed(() => canais.value[0]?.name || '');
const outrosCanais = computed(() => Math.max(canais.value.length - 1, 0));

const frase = computed(() => {
  if (estado.value === 'falhou') return t(`${NS}.TOPO.NAO_ABRIU`);
  if (estado.value === 'cotando') {
    const n = produtos.value.length;
    return t(`${NS}.TOPO.COTANDO`, { nome: nome.value, n }, n);
  }
  return t(`${NS}.TOPO.TITULO`);
});

const ondeAtende = computed(() => {
  if (!canal.value) return '';
  return outrosCanais.value
    ? t(
        `${NS}.TOPO.ATENDE_EM_VARIOS`,
        { canal: canal.value, n: outrosCanais.value },
        outrosCanais.value
      )
    : t(`${NS}.TOPO.ATENDE_EM`, { canal: canal.value });
});
</script>

<template>
  <CanaisHeroi
    data-topo-do-agente
    compacto
    :rotulo="t(`${NS}.TOPO.ROTULO`)"
    :frase="frase"
  >
    <template #logo>
      <span class="i-lucide-bot size-4" aria-hidden="true" />
    </template>
    <template v-if="estado === 'carregando'" #apoio>
      <p data-topo-carregando role="status" class="flex flex-col gap-2">
        <span class="sr-only">{{ t(`${NS}.CARREGANDO`) }}</span>
        <span
          aria-hidden="true"
          class="block h-4 rounded-full w-72 max-w-full bg-white/15 animate-pulse"
        />
      </p>
    </template>
    <template v-else-if="estado === 'cotando' || corretora" #apoio>
      <p
        data-topo-apoio
        class="flex flex-wrap items-center gap-x-3 gap-y-2 !text-base"
      >
        <span v-if="corretora">{{ corretora }}</span>
        <span
          v-if="corretora && ondeAtende"
          aria-hidden="true"
          class="rounded-full size-1 bg-white/50"
        />
        <span v-if="ondeAtende" data-topo-canal>{{ ondeAtende }}</span>
        <span
          v-if="estado === 'cotando'"
          data-selo-cotando
          class="inline-flex items-center gap-1.5 px-2.5 py-0.5 text-sm font-semibold rounded-full bg-white text-n-teal-11"
        >
          <span class="rounded-full size-2 bg-n-teal-9" aria-hidden="true" />
          {{ t(`${NS}.SELO.COTANDO`) }}
        </span>
      </p>
    </template>
    <template v-if="estado === 'falhou'" #destaque>
      <div
        data-nao-abriu
        role="alert"
        class="flex items-start gap-4 p-5 shadow-sm rounded-2xl bg-n-solid-1 text-n-slate-12"
      >
        <span
          aria-hidden="true"
          class="flex items-center justify-center rounded-xl shrink-0 size-10 bg-n-amber-3 text-n-amber-11"
        >
          <span class="i-lucide-triangle-alert size-5" />
        </span>
        <div class="flex flex-col gap-2 min-w-0">
          <p class="m-0 text-base font-semibold">
            {{ t(`${NS}.NAO_ABRIU.TITULO`) }}
          </p>
          <p class="m-0 text-sm text-n-slate-11">
            {{ t(`${NS}.NAO_ABRIU.TEXTO`) }}
          </p>
          <div class="mt-1">
            <AgenteBotao data-abrir-de-novo tamanho="lg" @click="carregar">
              {{ t(`${NS}.NAO_ABRIU.ABRIR_DE_NOVO`) }}
            </AgenteBotao>
          </div>
          <p
            v-if="falhas > 1"
            data-nao-abriu-de-novo
            class="m-0 mt-1 text-sm text-n-slate-11"
          >
            {{ t(`${NS}.NAO_ABRIU.DE_NOVO`) }}
            <router-link
              data-pedir-ajuda
              class="font-medium underline text-n-blue-11 underline-offset-2"
              :to="{
                name: 'central_de_ajuda',
                params: { accountId: route.params.accountId },
              }"
            >
              {{ t(`${NS}.NAO_ABRIU.AJUDA`) }}
            </router-link>
          </p>
        </div>
      </div>
    </template>
  </CanaisHeroi>
</template>
