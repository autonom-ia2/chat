<script setup>
import { useI18n } from 'vue-i18n';
import TopoDaCotacao from './TopoDaCotacao.vue';
import TopoDoAgente from '../agente/TopoDoAgente.vue';
import CorpoDoAgente from '../agente/CorpoDoAgente.vue';
import InsuranceConnectionsTab from '../InsuranceConnectionsTab.vue';

// #3703/#3704 — a casca da página Cotação no desenho novo (flag `cotacao_tela_nova`): o topo da aba escolhida, o
// encaixe da faixa do plano, as abas e o corpo da aba. Cada aba monta o próprio topo e o próprio corpo. A aba
// Conexão mostra a Conexões de hoje até a #3703 trazer TopoDaConexao/CorpoDaConexao.
// Slots:
// - `plano`: o aviso do plano no topo, no lugar do destaque (agente pausado pelo plano);
// - `faixa`: a FaixaDoPlano, entre o topo e as abas.
defineProps({
  aba: {
    type: String,
    required: true,
    validator: value => ['conexao', 'agente'].includes(value),
  },
});
const emit = defineEmits(['trocar']);

const { t } = useI18n();

const ABAS = [
  { chave: 'conexao', icone: 'i-lucide-plug-zap', rotulo: 'CONEXAO_NOVA' },
  { chave: 'agente', icone: 'i-lucide-bot', rotulo: 'AGENTE_NOVO' },
];
</script>

<template>
  <div
    data-cotacao-tela-nova
    class="w-full h-full overflow-y-auto bg-n-background"
  >
    <div class="flex flex-col w-full max-w-6xl gap-6 px-4 py-6 mx-auto md:px-6">
      <TopoDoAgente v-if="aba === 'agente'">
        <template v-if="$slots.plano" #plano>
          <slot name="plano" />
        </template>
      </TopoDoAgente>
      <TopoDaCotacao
        v-else
        data-topo-da-conexao
        :contexto="t('INSURANCE.CASCA.CONTEXTO')"
        :frase="t('INSURANCE.CASCA.CONEXAO_FRASE')"
      >
        <template v-if="$slots.plano" #plano>
          <slot name="plano" />
        </template>
      </TopoDaCotacao>
      <slot name="faixa" />
      <nav
        data-abas-da-cotacao
        :aria-label="t('INSURANCE.TABS.ROTULO')"
        class="inline-flex self-start gap-1 p-1 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
      >
        <button
          v-for="item in ABAS"
          :key="item.chave"
          type="button"
          :data-aba="item.chave"
          :aria-current="aba === item.chave ? 'page' : undefined"
          class="inline-flex items-center gap-2 px-4 text-base font-medium transition-colors min-h-11 rounded-xl"
          :class="
            aba === item.chave
              ? 'bg-n-blue-3 text-n-blue-11'
              : 'text-n-slate-11 hover:text-n-slate-12 hover:bg-n-alpha-1'
          "
          @click="emit('trocar', item.chave)"
        >
          <i :class="item.icone" class="size-4" aria-hidden="true" />
          {{ t(`INSURANCE.TABS.${item.rotulo}`) }}
        </button>
      </nav>
      <CorpoDoAgente v-if="aba === 'agente'" />
      <InsuranceConnectionsTab v-else />
    </div>
  </div>
</template>
