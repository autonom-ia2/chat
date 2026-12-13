<script setup>
import { computed, onMounted, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import InsuranceConnectionsTab from '../components/InsuranceConnectionsTab.vue';
import InsuranceAgentTab from '../components/InsuranceAgentTab.vue';
import CascaDaCotacao from '../components/casca/CascaDaCotacao.vue';
import OfertaDaCotacao from '../components/oferta/OfertaDaCotacao.vue';
import PlanoDaCotacao from '../components/plano/PlanoDaCotacao.vue';
import TravaDaSuspensao from '../components/plano/TravaDaSuspensao.vue';
import { usePlanoDaCotacao } from '../components/plano/usePlanoDaCotacao';
import { soAOferta } from '../cotacaoAbre';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { useFlags } from '../../agentes/composables/useAgentesDoPost';

// Página "Cotação" (PRD §8): um cabeçalho e duas abas — Conexões e Agente. Sem páginas
// adicionais no MVP. Cada aba é uma rota nomeada própria para o sidebar marcar o item ativo.
const props = defineProps({
  tab: {
    type: String,
    default: 'connections',
    validator: value => ['connections', 'agent'].includes(value),
  },
});

const { t } = useI18n();
const route = useRoute();
const router = useRouter();

const tabs = computed(() => [
  {
    key: 'connections',
    route: 'autonomia_insurance_connections',
    icon: 'i-lucide-plug-zap',
    label: t('INSURANCE.TABS.CONNECTIONS'),
  },
  {
    key: 'agent',
    route: 'autonomia_insurance_agent',
    icon: 'i-lucide-bot',
    label: t('INSURANCE.TABS.AGENT'),
  },
]);

const pillClass = key =>
  props.tab === key
    ? 'bg-n-solid-2 text-n-slate-12 shadow-sm'
    : 'text-n-slate-11 hover:text-n-slate-12';

// #3703/#3704 — com a flag, a página ganha o desenho novo (CascaDaCotacao). Sem ela, a tela de sempre, sem mudança.
// A aba escolhida vai na URL (`?aba=conexao|agente`), para um link da tela levar direto a ela; sem a query, vale a rota.
const telaNova = useFlags(FEATURE_FLAGS.COTACAO_TELA_NOVA);
const ABA_DA_ROTA = { connections: 'conexao', agent: 'agente' };
const ROTA_DA_ABA = {
  conexao: 'autonomia_insurance_connections',
  agente: 'autonomia_insurance_agent',
};
const aba = computed(() =>
  ROTA_DA_ABA[route.query.aba] ? route.query.aba : ABA_DA_ROTA[props.tab]
);
// Link com `?aba` de outra rota (feito à mão): a página vai para a rota da aba, e o menu lateral marca a certa.
watch(
  () => [telaNova.value, route.query.aba, route.name],
  () => {
    const destino = ROTA_DA_ABA[route.query.aba];
    if (telaNova.value && destino && route.name && route.name !== destino) {
      // O resto do endereço vai junto: `?acao=senha` (#3703) abre a senha nova na aba.
      router.replace({ name: destino, query: { ...route.query } });
    }
  },
  { immediate: true }
);
const trocarAba = chave => {
  if (chave === aba.value) return;
  router.push({ name: ROTA_DA_ABA[chave], query: { aba: chave } });
};

// #3719 PR 3c — a oferta (quem administra a conta sem a Cotação) no lugar das abas; com a página aberta, o plano: a
// faixa entre o topo e as abas, e a pausa do plano ou a suspensão no topo. "Quero testar grátis" relê a conta: a página
// troca a oferta pelas abas e lê o plano.
const { currentAccount } = useAccount();
const oferta = computed(() => soAOferta(currentAccount.value));
const {
  carregar: lerPlano,
  marcarBloqueada,
  paradoPeloPlano,
  plano,
  bloqueada,
} = usePlanoDaCotacao();
watch(
  () => currentAccount.value?.autonomia_insurance_bloqueada,
  marcarBloqueada,
  { immediate: true }
);
onMounted(() => {
  if (!oferta.value) lerPlano({ doZero: true });
});
watch(oferta, (agora, antes) => {
  if (antes && !agora) lerPlano();
});
const temPlano = computed(() => Boolean(plano.value) || bloqueada.value);

const onTabChanged = item => {
  if (item.key === props.tab) return;
  router.push({ name: item.route });
};
</script>

<template>
  <OfertaDaCotacao v-if="oferta" />
  <CascaDaCotacao v-else-if="telaNova" :aba="aba" @trocar="trocarAba">
    <template v-if="paradoPeloPlano" #plano="{ senhaAbaixo, naConexao }">
      <PlanoDaCotacao
        lugar="topo"
        :senha-abaixo="senhaAbaixo"
        :na-conexao="naConexao"
      />
    </template>
    <template v-if="temPlano" #faixa>
      <PlanoDaCotacao lugar="faixa" :aba="aba" />
    </template>
  </CascaDaCotacao>
  <div
    v-else
    class="flex flex-col w-full h-full overflow-hidden bg-n-background"
  >
    <header
      class="flex flex-col flex-shrink-0 gap-4 px-6 py-4 border-b border-n-weak"
    >
      <div class="flex items-center min-w-0 gap-3">
        <span
          class="flex items-center justify-center rounded-lg shrink-0 size-9 bg-n-iris-3 text-n-iris-11"
        >
          <span class="i-lucide-shield-check size-5" />
        </span>
        <div class="flex flex-col min-w-0">
          <h1 class="text-base font-medium leading-tight text-n-slate-12">
            {{ t('INSURANCE.TITLE') }}
          </h1>
          <p class="text-xs truncate text-n-slate-11">
            {{ t('INSURANCE.SUBTITLE') }}
          </p>
        </div>
      </div>

      <div
        role="tablist"
        class="inline-flex self-start items-center gap-1 p-1 rounded-lg bg-n-alpha-1"
      >
        <button
          v-for="item in tabs"
          :key="item.key"
          type="button"
          role="tab"
          :aria-selected="tab === item.key"
          class="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-md text-sm font-medium transition-colors"
          :class="pillClass(item.key)"
          @click="onTabChanged(item)"
        >
          <i :class="item.icon" class="size-4" />
          {{ item.label }}
        </button>
      </div>
    </header>

    <div class="flex-1 min-h-0 overflow-y-auto px-6 py-6">
      <div v-if="temPlano" class="flex flex-col gap-3 mb-6">
        <PlanoDaCotacao lugar="tudo" :aba="aba" />
      </div>
      <TravaDaSuspensao>
        <InsuranceConnectionsTab v-if="tab === 'connections'" />
        <InsuranceAgentTab v-else />
      </TravaDaSuspensao>
    </div>
  </div>
</template>
