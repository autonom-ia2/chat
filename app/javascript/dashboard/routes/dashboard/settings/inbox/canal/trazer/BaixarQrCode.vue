<script setup>
// #4012 — o QR Code do link do Direct, pronto para imprimir. O arquivo nasce no navegador; onde baixar não funciona, o mesmo
// toque abre a imagem, para salvar por lá. Sem conseguir desenhar, some: o link continua servindo.
import { onBeforeUnmount, ref, watch } from 'vue';
import { qrFileName, qrPngBlob } from '../../../booking/bookingQrFile';
import LinkComIcone from './LinkComIcone.vue';

const props = defineProps({
  url: { type: String, required: true },
  // O @ do Instagram: vira o nome do arquivo.
  nome: { type: String, default: '' },
  semDesenho: { type: Boolean, default: false },
});
const emit = defineEmits(['baixou']);
// A classe de quem usa vai para o quadro que aparece, e não para o invólucro sem caixa.
defineOptions({ inheritAttrs: false });

const imagem = ref('');
let desmontada = false;
const soltar = () => {
  if (imagem.value) URL.revokeObjectURL(imagem.value);
  imagem.value = '';
};
watch(
  () => props.url,
  async url => {
    soltar();
    try {
      const arquivo = await qrPngBlob(url);
      if (!desmontada && url === props.url)
        imagem.value = URL.createObjectURL(arquivo);
    } catch {
      // Sem a imagem, a tela fica só com o link.
    }
  },
  { immediate: true }
);
onBeforeUnmount(() => {
  desmontada = true;
  soltar();
});
</script>

<template>
  <div class="contents">
    <div
      v-if="imagem"
      class="flex flex-col items-center"
      v-bind="$attrs"
      data-qr-code
    >
      <img
        v-if="!semDesenho"
        :src="imagem"
        :alt="$t('INSTAGRAM_PORTAS.LINK.QR_NOME')"
        class="bg-white size-[10.5rem] rounded-xl ring-1 ring-n-weak"
      />
      <LinkComIcone
        class="!self-center mx-0"
        icone="i-lucide-download"
        :rotulo="$t('INSTAGRAM_PORTAS.LINK.QR')"
        :href="imagem"
        :baixar="qrFileName(nome, 'png')"
        data-baixar-qr
        @click="emit('baixou')"
      />
    </div>
  </div>
</template>
