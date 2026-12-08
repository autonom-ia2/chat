<script setup>
// Aba "Ligações" da caixa WAHA (#3502): lê e muda a chave no servidor. O desenho fica no LigacoesDaCaixaVisual.
import { onMounted, ref } from 'vue';
import LigacoesWahaAPI from 'dashboard/api/ligacoesWaha';
import LigacoesDaCaixaVisual from './LigacoesDaCaixaVisual.vue';

const props = defineProps({
  inbox: { type: Object, required: true },
});

const ligado = ref(false);
const situacao = ref('desligado');
// O que a pessoa pediu por último, para o "Tentar de novo".
const pedido = ref(true);

const mostrar = valor => {
  ligado.value = valor;
  situacao.value = valor ? 'ligado' : 'desligado';
};

const mudar = async ligar => {
  pedido.value = ligar;
  situacao.value = ligar ? 'ligando' : 'desligando';
  try {
    const { data } = await LigacoesWahaAPI.mudarChave(props.inbox.id, ligar);
    mostrar(data.ligada);
  } catch (_) {
    situacao.value = 'erro';
  }
};

onMounted(async () => {
  try {
    const { data } = await LigacoesWahaAPI.chave(props.inbox.id);
    mostrar(data.ligada);
  } catch (_) {
    mostrar(false);
  }
});
</script>

<template>
  <LigacoesDaCaixaVisual
    :situacao="situacao"
    :ligado="ligado"
    @alternar="mudar(!ligado)"
    @tentar-de-novo="mudar(pedido)"
  />
</template>
