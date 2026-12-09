<script setup>
// Aba "Ligações" da caixa WAHA (#3502): lê e muda a chave no servidor. O desenho fica no LigacoesDaCaixaVisual.
// Quem só vê a caixa lê a chave sem poder mudar; a caixa que ainda não pode ligar diz por quê e quem resolve.
// #3509: o limite opcional de ligações feitas por dia, desligado por padrão (nulo no servidor = sem limite).
import { onBeforeUnmount, onMounted, ref } from 'vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import LigacoesWahaAPI from 'dashboard/api/ligacoesWaha';
import LigacoesDaCaixaVisual from './LigacoesDaCaixaVisual.vue';
import MusicaDaCaixa from './MusicaDaCaixa.vue';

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
const limiteNaoSalvo = ref(false);
// O limite que o servidor tem gravado, para voltar a ele se a gravação não passar.
let limiteNoServidor = null;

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
  limiteNoServidor = limitePorDia.value;
};

// O número muda na tela na hora; o servidor recebe só o último, um pouco depois de a pessoa parar de tocar no + e no
// −, e um pedido por vez (o que chegar por último no servidor é sempre o último que a pessoa escolheu). O "Salvo."
// aparece depois de gravar; se não gravar, o número volta ao que o servidor tem e a tela diz como tentar de novo.
const ESPERA_PARA_SALVAR_MS = 600;
let relogioDoLimite = null;
let salvando = false;
// undefined = nada esperando para ir ao servidor (null é "sem limite").
let limiteAEnviar;
let limiteQueNaoPassou = null;

const enviarLimite = async () => {
  if (salvando || limiteAEnviar === undefined) return;
  const valor = limiteAEnviar;
  limiteAEnviar = undefined;
  salvando = true;
  try {
    const { data } = await LigacoesWahaAPI.mudarLimite(props.inbox.id, valor);
    if (limiteAEnviar === undefined) {
      mostrar(data);
      limiteSalvo.value = true;
    } else limiteNoServidor = data.limite_por_dia ?? null;
  } catch (_) {
    if (limiteAEnviar === undefined) {
      limiteQueNaoPassou = valor;
      limitePorDia.value = limiteNoServidor;
      limiteNaoSalvo.value = true;
    }
  } finally {
    salvando = false;
    enviarLimite();
  }
};

const salvarLimite = valor => {
  limiteSalvo.value = false;
  limiteNaoSalvo.value = false;
  limitePorDia.value = valor;
  limiteAEnviar = valor;
  clearTimeout(relogioDoLimite);
  relogioDoLimite = setTimeout(enviarLimite, ESPERA_PARA_SALVAR_MS);
};

// Saiu da aba antes de o relógio vencer: o último número escolhido ainda vai.
onBeforeUnmount(() => {
  clearTimeout(relogioDoLimite);
  enviarLimite();
});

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
  <div v-else class="flex flex-col gap-8">
    <LigacoesDaCaixaVisual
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
      :limite-nao-salvo="limiteNaoSalvo"
      @alternar="mudar(!ligado)"
      @tentar-de-novo="tentarDeNovo"
      @alternar-limite="
        salvarLimite(limitePorDia === null ? LIMITE_PADRAO : null)
      "
      @mudar-limite="salvarLimite"
      @tentar-salvar-limite="salvarLimite(limiteQueNaoPassou)"
    />
    <!-- #3512: a música que o cliente ouve em espera; só com as ligações pelo painel ligadas -->
    <MusicaDaCaixa v-if="ligado" :inbox="inbox" />
  </div>
</template>
