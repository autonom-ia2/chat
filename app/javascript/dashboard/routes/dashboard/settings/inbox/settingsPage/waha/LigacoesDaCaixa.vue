<script setup>
// Aba "Ligações" da caixa WAHA (#3502): lê e muda a chave no servidor. O desenho fica no LigacoesDaCaixaVisual.
// Quem só vê a caixa lê a chave sem poder mudar; a caixa que ainda não pode ligar diz por quê e quem resolve.
import { onMounted, ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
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

const mostrar = data => {
  lida.value = true;
  ligado.value = data.ligada;
  disponivel.value = data.disponivel;
  motivo.value = data.motivo || '';
  podeMudar.value = data.pode_mudar;
  situacao.value = data.ligada ? 'ligado' : 'desligado';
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

// #3530 — quem veio da linha "Ligações" de um agente (`?voltar=`) volta sozinho para ela assim que a caixa passa a
// receber ligações. Só caminho do próprio painel.
const route = useRoute();
const router = useRouter();
const voltarSeVeioDeFora = () => {
  const { voltar } = route.query;
  if (typeof voltar === 'string' && voltar.startsWith('/app/accounts/')) {
    router.push(voltar);
  }
};

const mudar = async ligar => {
  pedido.value = ligar;
  situacao.value = ligar ? 'ligando' : 'desligando';
  try {
    const { data } = await LigacoesWahaAPI.mudarChave(props.inbox.id, ligar);
    mostrar(data);
    if (data.ligada) voltarSeVeioDeFora();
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
    @alternar="mudar(!ligado)"
    @tentar-de-novo="tentarDeNovo"
  />
</template>
