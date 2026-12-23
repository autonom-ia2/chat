<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { pedacosQueDiferem } from '../../carteira/pdfParaConferir';
import { useTextosDoSeguro } from '../../carteira/useTextosDoSeguro';

// #4066 — o que está no cadastro e o que está no PDF, um embaixo do outro, com
// o trecho que difere marcado. É o `<dd>` de um campo: o nome dele fica com
// quem usa. O valor que não cabe ao lado do rótulo desce inteiro para a linha
// de baixo: número de apólice não se parte no meio.
const props = defineProps({
  campo: { type: String, required: true },
  antes: { type: [String, Number], default: null },
  noPdf: { type: [String, Number], default: null },
  // De um nome para outro muda tudo: não há o que marcar.
  marcar: { type: Boolean, default: true },
});

const LINHA = 'flex flex-wrap items-baseline gap-x-2';
const ROTULO = 'w-[5.5rem] shrink-0 text-sm text-n-slate-11';
const MARCA = 'rounded-sm bg-n-amber-4 dark:bg-n-amber-7 text-n-slate-12';

const { t } = useI18n();
const textos = useTextosDoSeguro();
const tp = chave => t(`RELACIONAMENTOS_CARTEIRA.PDF.CONFERIR.${chave}`);
const escrito = valor =>
  valor === null || valor === '' ? '' : textos.doCampo(props.campo, valor);

const noCadastro = computed(() => escrito(props.antes));
const pedacos = computed(() => {
  const doPdf = escrito(props.noPdf);
  // Do que estava em branco também muda tudo.
  return props.marcar && noCadastro.value
    ? pedacosQueDiferem(noCadastro.value, doPdf)
    : [{ texto: doPdf, difere: false }];
});
</script>

<template>
  <dd class="flex flex-col m-0 text-base leading-5 tabular-nums sm:leading-6">
    <span :class="LINHA">
      <span :class="ROTULO">{{ tp('NO_CADASTRO') }}</span>
      <span data-valor="cadastro" class="min-w-0 break-words text-n-slate-11">
        {{ noCadastro || tp('EM_BRANCO') }}
      </span>
    </span>
    <span :class="LINHA">
      <span :class="ROTULO">{{ tp('NO_PDF') }}</span>
      <span
        data-valor="pdf"
        class="min-w-0 font-semibold break-words text-n-slate-12"
      >
        <template v-for="(pedaco, i) in pedacos" :key="i">
          <mark v-if="pedaco.difere" :class="MARCA">{{ pedaco.texto }}</mark>
          <span v-else>{{ pedaco.texto }}</span>
        </template>
      </span>
    </span>
  </dd>
</template>
