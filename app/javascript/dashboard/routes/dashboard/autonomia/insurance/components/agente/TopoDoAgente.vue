<script setup>
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import TopoDaCotacao from '../casca/TopoDaCotacao.vue';
import TopoSemAgente from './TopoSemAgente.vue';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import DestaqueDoAgente from './DestaqueDoAgente.vue';
import { topoDoProblema } from './topoDoProblema';
import { useAgenteDaCotacao } from './useAgenteDaCotacao';

// #3704 — o topo da página Cotação quando a aba é o Agente de Cotação: o estado do agente numa frase, a corretora e o
// selo. Onde ele atende fica no quadro logo abaixo, com o botão para mudar (sem repetir aqui). Quando a leitura falha, o problema vem no topo, com o passo que resolve (abrir de novo; na
// segunda vez, o suporte).
const { t } = useI18n();
const route = useRoute();
const NS = 'INSURANCE.AGENTE_NOVO';
const {
  agente,
  nome,
  estado,
  falhas,
  tentando,
  produtos,
  problemas,
  situacaoConexao,
  carregar,
} = useAgenteDaCotacao();

// #3704 PR 3/4 — o agente existe e tem um problema: frase e selo do primeiro (DestaqueDoAgente traz o passo).
const problema = computed(() =>
  topoDoProblema({
    estado: estado.value,
    conexao: situacaoConexao.value,
    problemas: problemas.value,
    agente: nome.value,
    t,
  })
);

const corretora = computed(
  () => agente.value?.cotacao?.nome_corretora?.trim() || ''
);

const frase = computed(() => {
  if (estado.value === 'falhou') return t(`${NS}.TOPO.NAO_ABRIU`);
  if (estado.value === 'cotando') {
    const n = produtos.value.length;
    return t(`${NS}.TOPO.COTANDO`, { agente: nome.value, n }, n);
  }
  if (problema.value) return problema.value.frase;
  return t(`${NS}.TOPO.TITULO`);
});

// Só a corretora: em pausa, o canal já está na frase e no botão do destaque.
const linha = computed(() => [corretora.value]);
const selo = computed(() => {
  if (estado.value === 'cotando') {
    return { texto: t(`${NS}.SELO.COTANDO`), tom: 'ok' };
  }
  return problema.value?.selo || null;
});

// Abriu depois de uma falha, ou voltou a atender (o botão em foco sumiu com o cartão da pausa): o foco vai para a frase
// do topo, que diz o que a tela mostra agora.
const topo = ref(null);
const saiu = (antes, agora) => {
  if (antes === 'falhou') return agora !== 'falhou';
  return antes === 'pausado' && !['carregando', 'falhou'].includes(agora);
};
watch(estado, (agora, antes) => {
  if (!saiu(antes, agora)) return;
  nextTick(() => topo.value?.$el?.querySelector('h1')?.focus());
});
</script>

<template>
  <TopoSemAgente v-if="estado === 'sem_agente'" ref="topo">
    <template v-if="$slots.plano" #plano><slot name="plano" /></template>
  </TopoSemAgente>
  <TopoDaCotacao
    v-else
    ref="topo"
    data-topo-do-agente
    :contexto="t('INSURANCE.CASCA.CONTEXTO')"
    :frase="frase"
    :linha="linha"
    :selo="selo"
    :carregando="estado === 'carregando' ? t(`${NS}.CARREGANDO`) : ''"
  >
    <template v-if="$slots.plano" #plano>
      <slot name="plano" />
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
            <AgenteBotao
              data-abrir-de-novo
              tamanho="lg"
              :carregando="tentando"
              :rotulo-carregando="t(`${NS}.NAO_ABRIU.ABRINDO`)"
              @click="carregar"
            >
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
    <template v-else-if="problema" #destaque>
      <DestaqueDoAgente />
    </template>
  </TopoDaCotacao>
</template>
