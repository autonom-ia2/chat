<script>
// Com rede lenta, tocar em "Marcar" em duas imagens não abre duas janelas.
let janelaNaTela = false;
</script>

<script setup>
// A imagem anexada com o "Marcar" e a janela dela (#3328). A janela só é carregada
// quando a pessoa toca em "Marcar". `marcando` avisa a caixa de resposta para não enviar
// enquanto a janela está aberta.
import { computed, onBeforeUnmount, ref, shallowRef } from 'vue';
import FichaDaImagem from './FichaDaImagem.vue';

const props = defineProps({
  anexo: { type: Object, required: true },
  // (anexo, arquivo) => promessa que termina quando o anexo foi trocado.
  trocar: { type: Function, required: true },
});
const emit = defineEmits(['remover', 'marcando']);

const Janela = shallowRef(null);
const aberta = ref(false);

// Com o envio direto, o arquivo do anexo é o registro do servidor.
const arquivo = computed(() => {
  const { resource } = props.anexo;
  return {
    nome: resource.filename || resource.name,
    tipo: resource.content_type || resource.type,
    tamanho: resource.byte_size || resource.size,
  };
});

let naTela = true;
const abrir = async () => {
  const alvo = props.anexo;
  const { default: janela } = await import('./JanelaDeMarcar.vue');
  // Enviado ou removido enquanto a janela carregava.
  if (!naTela || alvo !== props.anexo || janelaNaTela) return;
  janelaNaTela = true;
  Janela.value = janela;
  aberta.value = true;
  emit('marcando', true);
};
const fechar = () => {
  janelaNaTela = false;
  aberta.value = false;
  emit('marcando', false);
};
onBeforeUnmount(() => {
  naTela = false;
  if (aberta.value) fechar();
});
</script>

<template>
  <FichaDaImagem
    :nome="arquivo.nome"
    :tamanho="arquivo.tamanho"
    :miniatura="anexo.thumb"
    :marcada="Boolean(anexo.marcada)"
    @marcar="abrir"
    @remover="emit('remover')"
  />
  <component
    :is="Janela"
    v-if="aberta"
    :src="anexo.thumb"
    :nome="arquivo.nome"
    :tipo="arquivo.tipo"
    :ao-salvar="marcado => trocar(anexo, marcado)"
    @fechar="fechar"
  />
</template>
