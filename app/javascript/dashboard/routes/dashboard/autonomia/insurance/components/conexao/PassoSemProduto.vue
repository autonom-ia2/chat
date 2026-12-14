<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useCanManage } from 'dashboard/composables/useCanManage';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import { useConexaoDaCotacao } from './useConexaoDaCotacao';
import { useAlertasDaConexao } from './useAlertasDaConexao';

// #3703 PR 4 — o passo do topo quando a conexão está pronta e não há produto: sem produto ninguém cota, com ou sem
// agente. Depois de uma leitura, o passo é liberar no Aggilizador; com a lista nunca lida, é ler. Quem só vê recebe
// a quem pedir, sem botão (o servidor recusaria).
const { t } = useI18n();
const NS = 'INSURANCE.CONEXAO_NOVA.ALERTA.SEM_PRODUTO';
const canManage = useCanManage('insurance_manage');
const { enviando, conferindo, conferirAgora } = useConexaoDaCotacao();
const { produtosLidos } = useAlertasDaConexao();

const titulo = computed(() =>
  produtosLidos.value ? t(`${NS}.TITULO`) : t(`${NS}.NAO_LIDO_TITULO`)
);
const texto = computed(() => {
  if (produtosLidos.value) {
    return canManage.value ? t(`${NS}.TEXTO`) : t(`${NS}.TEXTO_SO_VE`);
  }
  return canManage.value
    ? t(`${NS}.NAO_LIDO_TEXTO`)
    : t(`${NS}.NAO_LIDO_TEXTO_SO_VE`);
});
</script>

<template>
  <div
    data-passo-do-agente
    data-passo="sem-produto"
    class="flex flex-col gap-4 p-5 shadow-sm sm:flex-row sm:items-start rounded-2xl bg-n-solid-1 text-n-slate-12"
  >
    <span
      aria-hidden="true"
      class="flex items-center justify-center rounded-xl shrink-0 size-10 bg-n-amber-3 text-n-amber-11"
    >
      <span class="i-lucide-triangle-alert size-5" />
    </span>
    <div class="flex flex-col gap-2 min-w-0">
      <p class="m-0 text-base font-semibold">{{ titulo }}</p>
      <p class="m-0 text-sm text-n-slate-11">{{ texto }}</p>
      <div v-if="canManage" class="mt-1">
        <AgenteBotao
          data-passo-botao
          tamanho="lg"
          :carregando="enviando"
          :desabilitado="conferindo"
          @click="conferirAgora"
        >
          {{ t('INSURANCE.CONEXAO_NOVA.PRODUTOS.CONFERIR') }}
        </AgenteBotao>
      </div>
    </div>
  </div>
</template>
