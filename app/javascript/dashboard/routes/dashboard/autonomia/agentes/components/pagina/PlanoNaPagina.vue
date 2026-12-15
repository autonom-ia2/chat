<script setup>
import { computed, onMounted, ref, watch } from 'vue';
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
  // O OK foi tocado no cartão da pausa do topo (a Cotação), que já sumiu: esta faixa diz que o agente voltou.
  voltouNoTopo: { type: Boolean, default: false },
  // Os dois passos no cartão da pausa (#3807): a Cotação da tela nova.
  comPassos: { type: Boolean, default: false },
  // O campo da senha está logo abaixo do cartão (#3807): a aba Conexão.
  senhaAbaixo: { type: Boolean, default: false },
  // O cartão está na aba Conexão (#3807): o passo 2 fica sem o botão que leva até ela.
  naConexao: { type: Boolean, default: false },
  // #3912 PR 3: o plano sem agente (a Prospecção), com os seus textos na faixa e na janela.
  proprio: { type: String, default: '' },
});

// O estado novo também sobe (`atualizado`), para quem divide o plano com outras partes da página (a Cotação).
// `senha` (#3807): o passo "Digitar a senha nova" do cartão da pausa da Cotação; quem usa a página leva à Conexão.
const emit = defineEmits(['atualizado', 'senha', 'fechada']);

const { isAdmin } = useAdmin();
const atual = ref(props.plano);
// #3849: a faixa obedece ao servidor (`pode_mudar`, que vem com o plano relido). O papel da store é o de quando a
// página abriu: quem deixou de administrar com a janela aberta recebe 403, e a faixa passa a dizer quem administra,
// com o recado. A janela continua montada por `isAdmin`, para a recusa não sumir antes de ser lida.
const admin = computed(() => atual.value?.pode_mudar ?? isAdmin.value);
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
  emit('atualizado', payload);
};

// #3912 PR 3: a busca recusada pela pausa abre o OK daqui (PlanoDaProspeccao), dizendo que a busca não foi feita.
defineExpose({
  abrir: (tipo, opcoes) => janela.value?.abrir(tipo, opcoes),
});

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
    :admin="admin"
    :quem-resolve="quemResolve"
    :voltou="voltou || voltouNoTopo"
    :na-cotacao="naCotacao"
    :com-passos="comPassos"
    :senha-abaixo="senhaAbaixo"
    :na-conexao="naConexao"
    :proprio="proprio"
    @acao="tipo => janela?.abrir(tipo)"
    @senha="emit('senha')"
  />
  <JanelaDaCobranca
    v-if="isAdmin && mostraFaixa(atual)"
    ref="janela"
    :agente-id="agenteId"
    :nome="nome"
    :fonte="fonte"
    :proprio="proprio"
    @atualizado="atualizar"
    @fechada="emit('fechada')"
  />
</template>
