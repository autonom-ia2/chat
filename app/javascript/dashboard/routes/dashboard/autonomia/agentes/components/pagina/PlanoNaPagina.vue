<script setup>
import { onMounted, ref, watch } from 'vue';
import { useRouter } from 'vue-router';
import { useAdmin } from 'dashboard/composables/useAdmin';
import ContratadosAPI from 'dashboard/api/autonomia/contratados';
import FaixaDoPlano from './FaixaDoPlano.vue';
import JanelaDaCobranca from './JanelaDaCobranca.vue';
import { SITUACAO, mostraFaixa } from '../../utils/planoDoContratado';

// #3719 PR 2 — o plano do agente contratado na página: a faixa (FaixaDoPlano) e a confirmação da cobrança
// (JanelaDaCobranca). Começa com o plano que veio com o agente (`contratado.plano`) e troca pelo que o servidor devolve
// depois de aceitar ou parar, sem recarregar a página. Quem não administra busca, ao abrir, os nomes de quem administra
// (`quem_resolve`), para a faixa dizer a quem pedir; sem eles, a faixa diz "quem administra a conta".
// `fonte` (#3719 PR 3c): as rotas do plano; sem ela, as do agente contratado (ver JanelaDaCobranca).
const props = defineProps({
  agenteId: { type: [Number, String], default: null },
  nome: { type: String, required: true },
  plano: { type: Object, required: true },
  fonte: { type: Object, default: null },
  // A página é a Cotação: o recado para quem administra manda para ela.
  naCotacao: { type: Boolean, default: false },
});

// O estado novo também sobe (`atualizado`), para quem divide o plano com outras partes da página (a Cotação).
const emit = defineEmits(['atualizado']);

const { isAdmin } = useAdmin();
const router = useRouter();
const atual = ref(props.plano);
const quemResolve = ref([]);
const janela = ref(null);
// O OK tocado na pausa: a faixa diz uma vez que o agente voltou, em vez de sumir na linha discreta.
const voltou = ref(false);
// #3807: a faixa da Cotação esperando a senha do Aggilizador leva ao formulário da senha, na aba Conexão.
const agir = tipo => {
  if (tipo === 'conexao') {
    router.push({
      name: 'autonomia_insurance_connections',
      query: { aba: 'conexao', acao: 'senha' },
    });
    return;
  }
  janela.value?.abrir(tipo);
};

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
  emit('atualizado', payload);
};

onMounted(async () => {
  if (isAdmin.value) return;
  try {
    const { data } = await (props.fonte
      ? props.fonte.plano()
      : ContratadosAPI.plano(props.agenteId));
    atualizar(data.payload);
  } catch {
    // Sem os nomes, a faixa pede "para quem administra a conta": o recado continua valendo.
  }
});
</script>

<template>
  <FaixaDoPlano
    v-if="mostraFaixa(atual)"
    :plano="atual"
    :nome="nome"
    :admin="isAdmin"
    :quem-resolve="quemResolve"
    :voltou="voltou"
    :na-cotacao="naCotacao"
    @acao="agir"
  />
  <JanelaDaCobranca
    v-if="isAdmin && mostraFaixa(atual)"
    ref="janela"
    :agente-id="agenteId"
    :nome="nome"
    :fonte="fonte"
    @atualizado="atualizar"
  />
</template>
