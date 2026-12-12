<script setup>
import { computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import PlanoNaPagina from '../../../agentes/components/pagina/PlanoNaPagina.vue';
import FaixaDaSuspensao from './FaixaDaSuspensao.vue';
import { mostraFaixa } from '../../../agentes/utils/planoDoContratado';
import { usePlanoDaCotacao } from './usePlanoDaCotacao';
import { useAgenteDaCotacao } from '../agente/useAgenteDaCotacao';

// #3719 PR 3c — o plano do Agente de Cotação na página, em dois lugares:
// - `topo`: o que para o agente (a suspensão; a pausa do plano, com "OK, quero continuar"), no lugar do destaque;
// - `faixa`: entre o topo e as abas — os dias grátis guardados (o plano começou, o agente ainda não existe), os dias
//   grátis contando e a cobrança (a FaixaDoPlano dos contratados, com a janela da cobrança);
// - `tudo`: os dois juntos, na tela antiga (sem a flag `cotacao_tela_nova`), acima das abas.
// Quem não administra vê a mesma faixa sem botão, com o nome de quem administra (FaixaDoPlano).
const props = defineProps({
  lugar: {
    type: String,
    default: 'faixa',
    validator: v => ['topo', 'faixa', 'tudo'].includes(v),
  },
});

const { t } = useI18n();
const {
  plano,
  carregar,
  atualizar,
  bloqueada,
  pausadoPeloPlano,
  paradoPeloPlano,
  diasGuardados,
  fonte,
} = usePlanoDaCotacao();
const { agente, nome, estado } = useAgenteDaCotacao();
// Só o que se sabe que não tem agente (o plano diz, ou a leitura do agente): na dúvida, o aviso fala das cotações em
// andamento.
const semAgente = computed(
  () => plano.value?.agente_criado === false || estado.value === 'sem_agente'
);

const noTopo = computed(() => props.lugar !== 'faixa');
const naFaixa = computed(() => props.lugar !== 'topo');
const dias = computed(() => plano.value?.dias_gratis || 0);

// O agente nasceu com os dias guardados: os dias começam a contar no servidor, e a faixa relê o plano (a contagem e o
// aceite). Só a faixa relê, para o topo e a faixa juntos não lerem duas vezes.
watch(
  () => agente.value?.id,
  (agora, antes) => {
    if (naFaixa.value && agora && !antes && diasGuardados.value) carregar();
  }
);
</script>

<template>
  <FaixaDaSuspensao
    v-if="noTopo && bloqueada"
    :com-titulo="lugar === 'tudo'"
    :com-agente="!semAgente"
  />
  <PlanoNaPagina
    v-else-if="noTopo && pausadoPeloPlano"
    :plano="plano"
    :nome="nome"
    :fonte="fonte"
    na-cotacao
    @atualizado="atualizar"
  />
  <template v-if="naFaixa && !paradoPeloPlano">
    <div
      v-if="diasGuardados"
      data-dias-guardados
      role="status"
      class="flex items-start gap-3 px-4 py-3 text-base border rounded-xl bg-n-blue-3 border-n-blue-4 text-n-blue-11"
    >
      <span class="mt-0.5 i-lucide-gift size-5 shrink-0" aria-hidden="true" />
      <span class="flex flex-col gap-1">
        <strong class="font-semibold">
          {{ t('INSURANCE.PLANO.GUARDADOS_TITULO', { dias }, dias) }}
        </strong>
        <span>{{ t('INSURANCE.PLANO.GUARDADOS_TEXTO') }}</span>
      </span>
    </div>
    <PlanoNaPagina
      v-else-if="mostraFaixa(plano)"
      :plano="plano"
      :nome="nome"
      :fonte="fonte"
      na-cotacao
      @atualizado="atualizar"
    />
  </template>
</template>
