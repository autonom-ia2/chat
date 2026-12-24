<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { estaValendo } from '../../fonte/selosDoSeguro';
import { quandoDoSeguro } from '../../carteira/quandoDoSeguro';
import { useTextosDoSeguro } from '../../carteira/useTextosDoSeguro';
import SeloDoSeguro from './SeloDoSeguro.vue';

// #2897 — o topo da gaveta do seguro: o selo, "Abrir a ficha" (da pessoa ou da
// empresa segurada, cujo nome fica no cabeçalho da gaveta, #4066) e UMA frase
// que diz como o seguro está agora (quando vence, há quanto venceu ou quando foi
// cancelado). A regra do tempo é a mesma da lista e da ficha
// (`quandoDoSeguro`). O seguro que vale e ainda não tem o PDF guardado diz isso
// em seguida. O próximo passo (o botão) fica no rodapé da gaveta.
const props = defineProps({
  seguro: { type: Object, required: true },
  agora: { type: Number, default: () => Date.now() },
  // #4148 — conferindo de quem é o seguro, o link levaria à ficha que é a dúvida.
  semFicha: { type: Boolean, default: false },
});
const emit = defineEmits(['abrirSegurado']);

const { t } = useI18n();
const textos = useTextosDoSeguro();
const tf = (chave, valores) =>
  t(`RELACIONAMENTOS_CARTEIRA.GAVETA.FRASE.${chave}`, valores);

// Para leitor de tela, o link diz de quem é a ficha.
const abrirFicha = computed(() =>
  t('RELACIONAMENTOS_CARTEIRA.GAVETA.ABRIR_FICHA')
);
const nomeDoBotao = computed(() =>
  [props.seguro.segurado.nome, abrirFicha.value].join(' ')
);

const frases = computed(() => {
  const { seguro, agora } = props;
  const { id, count, data } = quandoDoSeguro(seguro, agora);
  return [
    tf(id, { count, data: data ? textos.dataInteira(data) : '' }),
    estaValendo(seguro, agora) && !seguro.temPdf ? tf('SEM_PDF') : '',
  ].filter(Boolean);
});
</script>

<template>
  <div class="flex flex-col gap-2">
    <div class="flex flex-wrap items-center gap-x-3 gap-y-2">
      <SeloDoSeguro :seguro="seguro" :agora="agora" />
      <button
        v-if="!semFicha"
        type="button"
        data-carteira="abrir-segurado"
        :aria-label="nomeDoBotao"
        class="relative inline-flex items-center p-0 text-base font-medium underline bg-transparent border-0 rounded-lg min-h-6 underline-offset-2 text-n-blue-11 before:absolute before:content-[''] before:inset-x-0 before:-inset-y-2.5 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-brand"
        @click="emit('abrirSegurado', seguro.segurado)"
      >
        {{ abrirFicha }}
      </button>
    </div>
    <p
      data-carteira="frase-do-seguro"
      class="m-0 text-xl font-semibold leading-snug text-balance text-n-slate-12"
    >
      {{ frases.join(' ') }}
    </p>
  </div>
</template>
