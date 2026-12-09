<script setup>
// Aba "Ligações" da caixa WAHA (#3502): lê e muda a chave no servidor. O desenho fica no LigacoesDaCaixaVisual.
// Quem só vê a caixa lê a chave sem poder mudar; a caixa que ainda não pode ligar diz por quê e quem resolve.
// #3509: o limite opcional de ligações feitas por dia, desligado por padrão (nulo no servidor = sem limite).
import { onMounted, ref } from 'vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import LigacoesWahaAPI from 'dashboard/api/ligacoesWaha';
import LigacoesDaCaixaVisual from './LigacoesDaCaixaVisual.vue';

const props = defineProps({
  inbox: { type: Object, required: true },
});

const ligado = ref(false);
const situacao = ref('desligado');
const disponivel = ref(true);
const motivo = ref('');
const podeMudar = ref(false);
// Até ler a chave, nada de mostrar "Desligado" nem deixar tocar na chave.
const lida = ref(false);
// O que a pessoa pediu por último, para o "Tentar de novo".
const pedido = ref(true);
const LIMITE_PADRAO = 20;
const liga = ref(false);
const limitePorDia = ref(null);
const feitasHoje = ref(0);
const limiteSalvo = ref(false);

const mostrar = data => {
  lida.value = true;
  ligado.value = data.ligada;
  disponivel.value = data.disponivel;
  motivo.value = data.motivo || '';
  podeMudar.value = data.pode_mudar;
  situacao.value = data.ligada ? 'ligado' : 'desligado';
  liga.value = data.liga === true;
  limitePorDia.value = data.limite_por_dia ?? null;
  feitasHoje.value = data.feitas_hoje ?? 0;
};

// O "Salvo." aparece depois de o servidor gravar; erro volta ao que estava.
const salvarLimite = async valor => {
  limiteSalvo.value = false;
  const antes = limitePorDia.value;
  limitePorDia.value = valor;
  try {
    const { data } = await LigacoesWahaAPI.mudarLimite(props.inbox.id, valor);
    mostrar(data);
    limiteSalvo.value = true;
  } catch (_) {
    limitePorDia.value = antes;
  }
};

const ler = async () => {
  try {
    const { data } = await LigacoesWahaAPI.chave(props.inbox.id);
    mostrar(data);
  } catch (_) {
    lida.value = true;
    situacao.value = 'erro_leitura';
  }
};

const mudar = async ligar => {
  pedido.value = ligar;
  situacao.value = ligar ? 'ligando' : 'desligando';
  try {
    const { data } = await LigacoesWahaAPI.mudarChave(props.inbox.id, ligar);
    mostrar(data);
  } catch (_) {
    situacao.value = 'erro';
  }
};

const tentarDeNovo = () => {
  if (situacao.value === 'erro_leitura') {
    lida.value = false;
    ler();
    return;
  }
  mudar(pedido.value);
};

onMounted(ler);
</script>

<template>
  <Spinner v-if="!lida" class="size-6 text-n-slate-11" />
  <LigacoesDaCaixaVisual
    v-else
    :situacao="situacao"
    :ligado="ligado"
    :disponivel="disponivel"
    :motivo="motivo"
    :pode-mudar="podeMudar"
    :liga="liga"
    :limite-ligado="limitePorDia !== null"
    :limite-por-dia="limitePorDia ?? LIMITE_PADRAO"
    :feitas-hoje="feitasHoje"
    :limite-salvo="limiteSalvo"
    @alternar="mudar(!ligado)"
    @tentar-de-novo="tentarDeNovo"
    @alternar-limite="
      salvarLimite(limitePorDia === null ? LIMITE_PADRAO : null)
    "
    @mudar-limite="salvarLimite"
  />
</template>
