<script setup>
import { computed, onMounted, ref, toRef } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import AgenteGaveta from '../../../agentes/components/AgenteGaveta.vue';
import AgenteErro from '../../../agentes/components/AgenteErro.vue';
import GavetaOndeQuando from '../../../agentes/components/pagina/GavetaOndeQuando.vue';
import GavetaOndeQuandoFase2 from '../../../agentes/components/pagina/GavetaOndeQuandoFase2.vue';
import {
  ESTADO_PAGINA,
  useAgenteDaPagina,
} from '../../../agentes/composables/useAgenteDaPagina';
import { useCanaisDoAgente } from '../../../agentes/composables/useCanaisDoAgente';
import { useFase2 } from '../../../agentes/composables/useFase2';
import { ESTADO, TRABALHANDO } from '../../../agentes/utils/estadoDoAgente';
import { estadoDeOperacao } from '../../../agentes/utils/pagina';
import {
  caixasDaEquipe,
  recebeEmOutrasCaixas,
} from '../../../agentes/utils/ondeTrabalha';
import { horariosDasCaixas } from '../../../agentes/utils/horarios';

// #3704 PR 3 (decisões 3 e 4) — "Onde e quando {agente} atende" aberta na própria aba Cotação, sem levar a pessoa à
// página do agente. É a mesma gaveta da página dele, com os mesmos dados: a que a conta usa (Fase 2 ou não), o
// agente completo e as caixas com quem responde em cada uma. Ela já traz o "quando", a troca quando outro agente
// responde no canal e os erros com "Tentar de novo".
//   modo 'voltar'  — sem canal (Começar a atender) ou em pausa (Voltar a atender);
//   modo 'alterar' — atendendo: mudar o canal ou o "quando".
// Enquanto o agente completo chega, a gaveta mostra que está carregando; se a leitura falhar, o erro com "Tentar de
// novo" (nada mudou). `pronto` avisa a aba para reler o agente.
const props = defineProps({
  agenteId: { type: Number, required: true },
  nome: { type: String, required: true },
  modo: {
    type: String,
    default: 'voltar',
    validator: v => ['alterar', 'voltar'].includes(v),
  },
});
const emit = defineEmits(['fechar', 'pronto']);

const { t } = useI18n();
const NS = 'INSURANCE.AGENTE_NOVO.PROBLEMA.ONDE';
const idRef = toRef(props, 'agenteId');
const { agente, estado, carregar } = useAgenteDaPagina(idRef);
const canais = useCanaisDoAgente(idRef);
const caixas = useMapGetter('inboxes/getInboxes');
const fase2 = useFase2();
const store = useStore();
// Na Fase 2, a gaveta de "alterar" de um agente parado oferece "Voltar a atender": a mesma gaveta passa ao modo
// 'voltar', como na página do agente.
const modoAtual = ref(props.modo);

onMounted(() => {
  carregar();
  canais.carregar();
});

const pronto = computed(
  () => estado.value === ESTADO_PAGINA.PRONTO && Boolean(agente.value?.id)
);
const falhou = computed(
  () =>
    estado.value === ESTADO_PAGINA.ERRO ||
    estado.value === ESTADO_PAGINA.NAO_EXISTE
);

// O mesmo "atendendo" que a página do agente passa à gaveta (com a Fase 2, quem trabalha na equipe também).
const operacao = computed(() => estadoDeOperacao(agente.value));
const atendendo = computed(() =>
  fase2.value
    ? TRABALHANDO.includes(operacao.value)
    : operacao.value === ESTADO.ATENDENDO
);
const recebeEmOutras = computed(
  () => fase2.value && recebeEmOutrasCaixas(agente.value)
);
const equipeAtual = computed(() =>
  recebeEmOutras.value &&
  canais.estado.value === 'pronto' &&
  !canais.semLeitura.value
    ? caixasDaEquipe(props.agenteId, canais.canais.value).map(
        canal => canal.inbox_id
      )
    : []
);
const horarios = computed(() => horariosDasCaixas(caixas.value, t));
const Gaveta = computed(() =>
  fase2.value ? GavetaOndeQuandoFase2 : GavetaOndeQuando
);

const tentarDeNovo = () => {
  carregar();
  canais.carregar();
};

// Mudou o canal ou o agente voltou: a gaveta já avisou (o aviso dela diz onde ele atende agora); a aba relê.
const mudou = async () => {
  canais.carregar();
  emit('pronto');
  try {
    await store.dispatch('autonomiaAgents/show', props.agenteId);
  } catch {
    // O canal já mudou; a gaveta relê o agente ao abrir de novo.
  }
};
</script>

<template>
  <component
    :is="Gaveta"
    v-if="pronto"
    :key="modoAtual"
    data-onde-atende-na-cotacao
    :agente="agente"
    :nome="nome"
    :modo="modoAtual"
    :atendendo="atendendo"
    :canais="canais.canais.value"
    :estado-canais="canais.estado.value"
    :atuais="canais.atuais.value"
    :sem-leitura="canais.semLeitura.value"
    :horarios="horarios"
    :recebe-em-outras="recebeEmOutras"
    :equipe-atual="equipeAtual"
    :caixas="caixas"
    @fechar="emit('fechar')"
    @pronto="mudou"
    @reler="canais.carregar()"
    @voltar-a-atender="modoAtual = 'voltar'"
  />
  <AgenteGaveta
    v-else
    data-onde-atende-carregando
    :titulo="t('AGENTS.JORNADA.ONDE_QUANDO.TITULO', { nome })"
    @fechar="emit('fechar')"
  >
    <AgenteErro
      v-if="falhou"
      data-onde-atende-erro
      :titulo="t(`${NS}.ERRO`, { agente: nome })"
      :garantia="t(`${NS}.ERRO_GARANTIA`)"
      :acao="t('AGENTS.JORNADA.COMUM.TENTAR_DE_NOVO')"
      @acao="tentarDeNovo"
    />
    <p
      v-else
      role="status"
      class="flex items-center gap-2 p-4 m-0 text-sm rounded-2xl bg-n-slate-2 text-n-slate-11"
    >
      <span
        class="i-lucide-loader-circle size-4 shrink-0 motion-safe:animate-spin"
        aria-hidden="true"
      />
      {{ t(`${NS}.CARREGANDO`, { agente: nome }) }}
    </p>
  </AgenteGaveta>
</template>
