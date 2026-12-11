<script setup>
import { onMounted, ref, watch } from 'vue';
import { useAdmin } from 'dashboard/composables/useAdmin';
import ContratadosAPI from 'dashboard/api/autonomia/contratados';
import FaixaDoPlano from './FaixaDoPlano.vue';
import JanelaDaCobranca from './JanelaDaCobranca.vue';
import { SITUACAO, mostraFaixa } from '../../utils/planoDoContratado';

// #3719 PR 2 — o plano do agente contratado na página: a faixa (FaixaDoPlano) e a confirmação da cobrança
// (JanelaDaCobranca). Começa com o plano que veio com o agente (`contratado.plano`) e troca pelo que o servidor devolve
// depois de aceitar ou parar, sem recarregar a página. Quem não administra busca, ao abrir, os nomes de quem administra
// (`quem_resolve`), para a faixa dizer a quem pedir; sem eles, a faixa diz "quem administra a conta".
const props = defineProps({
  agenteId: { type: [Number, String], required: true },
  nome: { type: String, required: true },
  plano: { type: Object, required: true },
});

const { isAdmin } = useAdmin();
const atual = ref(props.plano);
const quemResolve = ref([]);
const janela = ref(null);
// O OK tocado na pausa: a faixa diz uma vez que o agente voltou, em vez de sumir na linha discreta.
const voltou = ref(false);

watch(
  () => props.plano,
  novo => {
    atual.value = novo;
  }
);

const atualizar = payload => {
  voltou.value =
    atual.value.situacao === SITUACAO.PAUSADO &&
    payload.situacao !== SITUACAO.PAUSADO;
  atual.value = payload;
  quemResolve.value = payload.quem_resolve || quemResolve.value;
};

onMounted(async () => {
  if (isAdmin.value) return;
  try {
    const { data } = await ContratadosAPI.plano(props.agenteId);
    atualizar(data.payload);
  } catch {
    // Sem os nomes, a faixa pede "para quem administra a conta": o recado continua valendo.
  }
});
</script>

<template>
  <template v-if="mostraFaixa(atual)">
    <FaixaDoPlano
      :plano="atual"
      :nome="nome"
      :admin="isAdmin"
      :quem-resolve="quemResolve"
      :voltou="voltou"
      @acao="tipo => janela?.abrir(tipo)"
    />
    <JanelaDaCobranca
      v-if="isAdmin"
      ref="janela"
      :agente-id="agenteId"
      :nome="nome"
      @atualizado="atualizar"
    />
  </template>
</template>
