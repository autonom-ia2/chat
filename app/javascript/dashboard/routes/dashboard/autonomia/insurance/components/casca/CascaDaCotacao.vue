<script setup>
import { computed, onMounted, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import TopoDoAgente from '../agente/TopoDoAgente.vue';
import CorpoDoAgente from '../agente/CorpoDoAgente.vue';
import TopoDaConexao from '../conexao/TopoDaConexao.vue';
import CorpoDaConexao from '../conexao/CorpoDaConexao.vue';
import { useAgenteDaCotacao } from '../agente/useAgenteDaCotacao';
import TravaDaSuspensao from '../plano/TravaDaSuspensao.vue';
import { usePlanoDaCotacao } from '../plano/usePlanoDaCotacao';
import TopoDaCotacao from './TopoDaCotacao.vue';
import { statusDaConexao } from '../conexao/statusDaConexao';
import { CONNECTION_STATES } from '../../insuranceContract';

// #3703/#3704 — a casca da página Cotação no desenho novo (flag `cotacao_tela_nova`): o topo da aba escolhida, o
// encaixe da faixa do plano, as abas e o corpo da aba. Cada aba monta o próprio topo e o próprio corpo
// (TopoDoAgente/CorpoDoAgente; TopoDaConexao/CorpoDaConexao).
// Slots:
// - `plano`: o aviso do plano no topo, no lugar do destaque (agente pausado pelo plano). Com a Cotação suspensa, o topo é
//   um só nas duas abas e diz isso: "Crie o seu agente" ou "cotando" ali seria mentira;
// - `faixa`: a FaixaDoPlano, entre o topo e as abas.
const props = defineProps({
  aba: {
    type: String,
    required: true,
    validator: value => ['conexao', 'agente'].includes(value),
  },
});
const emit = defineEmits(['trocar']);

const { t } = useI18n();
const { bloqueada } = usePlanoDaCotacao();

// A casca é dona da leitura do agente: ela fica montada enquanto a página existe, então trocar de aba não lê de novo
// nem pisca o esqueleto. Salvar algo devolve o agente inteiro (`trocar`), sem reler. Voltando à aba Agente, relê o
// agente e a conexão em silêncio: o que mudou na aba Conexão (desconectou, um ramo a mais) aparece sem piscar.
const { carregar, atualizar, estado } = useAgenteDaCotacao();
onMounted(carregar);

// #3719 PR 3c — suspensa e sem nada para ler na aba (sem o agente, ou sem a conexão): a trava diz numa linha o que vem
// quando a Cotação voltar, em vez de mostrar a configuração inteira desligada.
const vazia = computed(() => {
  const semAgente = estado.value === 'sem_agente';
  const semConexao = statusDaConexao.value === CONNECTION_STATES.NOT_CONFIGURED;
  if (props.aba === 'agente') {
    if (!semAgente) return null;
    return semConexao ? 'AMBOS' : 'AGENTE';
  }
  return semConexao ? 'CONEXAO' : null;
});
watch(
  () => props.aba,
  aba => {
    if (aba === 'agente') atualizar();
  }
);

// No celular, o rótulo curto cabe numa linha; do md para cima, o longo.
const ABAS = [
  {
    chave: 'conexao',
    icone: 'i-lucide-plug-zap',
    rotulo: 'CONEXAO_NOVA',
    curto: 'CONEXAO_CURTA',
  },
  {
    chave: 'agente',
    icone: 'i-lucide-bot',
    rotulo: 'AGENTE_NOVO',
    curto: 'AGENTE_CURTA',
  },
];
</script>

<template>
  <div
    data-cotacao-tela-nova
    class="w-full h-full overflow-y-auto bg-n-background"
  >
    <div class="flex flex-col w-full max-w-6xl gap-6 px-4 py-6 mx-auto md:px-6">
      <TopoDaCotacao
        v-if="bloqueada"
        data-topo-da-suspensao
        :contexto="t('INSURANCE.CASCA.CONTEXTO')"
        :frase="t('INSURANCE.PLANO.SUSPENSA.TITULO')"
      >
        <template v-if="$slots.plano" #plano>
          <slot name="plano" />
        </template>
      </TopoDaCotacao>
      <TopoDoAgente v-else-if="aba === 'agente'">
        <template v-if="$slots.plano" #plano>
          <slot name="plano" />
        </template>
      </TopoDoAgente>
      <TopoDaConexao v-else>
        <template v-if="$slots.plano" #plano="escopo">
          <slot name="plano" v-bind="escopo" />
        </template>
      </TopoDaConexao>
      <slot name="faixa" />
      <nav
        data-abas-da-cotacao
        :aria-label="t('INSURANCE.TABS.ROTULO')"
        class="grid w-full grid-cols-2 gap-1 p-1 shadow-sm md:inline-flex md:w-auto md:self-start rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
      >
        <button
          v-for="item in ABAS"
          :key="item.chave"
          type="button"
          :data-aba="item.chave"
          :aria-current="aba === item.chave ? 'page' : undefined"
          class="inline-flex items-center justify-center gap-2 px-4 text-base font-medium transition-colors min-h-11 rounded-xl"
          :class="
            aba === item.chave
              ? 'bg-n-blue-3 text-n-blue-11'
              : 'text-n-slate-11 hover:text-n-slate-12 hover:bg-n-alpha-1'
          "
          @click="emit('trocar', item.chave)"
        >
          <i :class="item.icone" class="size-4 shrink-0" aria-hidden="true" />
          <span class="md:hidden">{{ t(`INSURANCE.TABS.${item.curto}`) }}</span>
          <span class="hidden md:inline">
            {{ t(`INSURANCE.TABS.${item.rotulo}`) }}
          </span>
        </button>
      </nav>
      <TravaDaSuspensao :vazia="vazia">
        <CorpoDoAgente v-if="aba === 'agente'" />
        <CorpoDaConexao v-else />
      </TravaDaSuspensao>
    </div>
  </div>
</template>
