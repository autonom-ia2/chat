<script setup>
// Aba "Ligações" da caixa WAHA (#3502): lê e muda a chave no servidor. O desenho fica no LigacoesDaCaixaVisual.
// Quem só vê a caixa lê a chave sem poder mudar; a caixa que ainda não pode ligar diz por quê e quem resolve.
import { onMounted, ref } from 'vue';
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
      @alternar="mudar(!ligado)"
      @tentar-de-novo="tentarDeNovo"
    />
    <!-- #3512: a música que o cliente ouve em espera; só com as ligações pelo painel ligadas -->
    <MusicaDaCaixa v-if="ligado" :inbox="inbox" />
  </div>
</template>
