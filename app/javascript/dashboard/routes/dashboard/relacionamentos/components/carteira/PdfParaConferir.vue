<script setup>
import { computed, useId, useTemplateRef } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import { CASOS, pedacosQueDiferem } from '../../carteira/pdfParaConferir';
import { useTextosDoSeguro } from '../../carteira/useTextosDoSeguro';

// #4066 — o aviso do topo da gaveta quando o PDF guardado está diferente do
// cadastro: o que houve, os dois valores um embaixo do outro (com o que difere
// marcado) e "Ver PDF". Os botões que resolvem ficam no rodapé da gaveta; só
// quando ele é do dia (`usarAqui`, carteira/rodapeDoSeguro.js) "Usar o que está
// no PDF" vem aqui dentro, cinza. `verPdf` falso: o rodapé já tem "Ver PDF".
//   aviso: { caso, segurado, mudancas: [{ campo, antes, noPdf }] }
const props = defineProps({
  aviso: { type: Object, required: true },
  verPdf: { type: Boolean, default: true },
  usarAqui: { type: Boolean, default: false },
  ocupado: { type: Boolean, default: false },
});
const emit = defineEmits(['verPdf', 'usar']);

// "Ver PDF", com a área de toque de 44 px (o ::before).
const LINK =
  "relative inline-flex items-center gap-2 p-0 font-medium underline bg-transparent border-0 rounded-lg underline-offset-2 text-n-blue-11 before:absolute before:content-[''] before:inset-x-0 before:-inset-y-3 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-brand";
const MARCA = 'rounded-sm bg-n-amber-4 dark:bg-n-amber-7 text-n-slate-12';

const { t } = useI18n();
const textos = useTextosDoSeguro();
const idDoTitulo = useId();
const titulo = useTemplateRef('titulo');
const tp = chave => t(`RELACIONAMENTOS_CARTEIRA.PDF.CONFERIR.${chave}`);
const doCaso = chave => tp(`${props.aviso.caso.toUpperCase()}.${chave}`);

const escrito = (campo, valor) =>
  valor === null || valor === '' ? '' : textos.doCampo(campo, valor);

const linhas = computed(() =>
  props.aviso.mudancas.map(({ campo, antes, noPdf }) => {
    const noCadastro = escrito(campo, antes);
    const doPdf = escrito(campo, noPdf);
    // De um nome para outro muda tudo, e do que estava em branco também: não há
    // o que marcar.
    const marca = noCadastro && props.aviso.caso !== CASOS.OUTRO;
    return {
      campo,
      nome: t(`RELACIONAMENTOS_CARTEIRA.CAMPOS.${campo.toUpperCase()}`),
      noCadastro: noCadastro || tp('EM_BRANCO'),
      pedacos: marca
        ? pedacosQueDiferem(noCadastro, doPdf)
        : [{ texto: doPdf, difere: false }],
    };
  })
);

defineExpose({ focar: () => titulo.value?.focus() });
</script>

<template>
  <section
    data-carteira="pdf-para-conferir"
    :data-caso="aviso.caso"
    :aria-labelledby="idDoTitulo"
    class="flex flex-col gap-3 p-4 border rounded-2xl bg-n-amber-2 border-n-amber-4 sm:gap-4 sm:p-6"
  >
    <div class="flex flex-col gap-2">
      <div class="flex items-start gap-2">
        <span
          aria-hidden="true"
          class="mt-1 i-lucide-file-warning size-5 shrink-0 text-n-amber-11"
        />
        <h3
          :id="idDoTitulo"
          ref="titulo"
          tabindex="-1"
          class="m-0 text-lg font-semibold leading-7 outline-none text-balance text-n-slate-12"
        >
          {{ doCaso('TITULO') }}
        </h3>
      </div>
      <p class="m-0 text-base leading-6 text-n-slate-12">
        {{ doCaso('APOIO') }}
      </p>
    </div>
    <dl
      v-if="linhas.length"
      class="m-0 border divide-y rounded-xl bg-n-solid-1 border-n-weak divide-n-weak"
    >
      <div
        v-for="(linha, indice) in linhas"
        :key="linha.campo"
        :data-mudanca="linha.campo"
        class="flex flex-col gap-2 px-3 py-2 sm:px-4 sm:py-3"
      >
        <dt
          class="flex items-center justify-between text-sm font-medium text-n-slate-12"
        >
          {{ linha.nome }}
          <button
            v-if="verPdf && indice === 0"
            type="button"
            data-carteira="ver-pdf-do-aviso"
            class="text-sm"
            :class="LINK"
            @click="emit('verPdf')"
          >
            <span
              aria-hidden="true"
              class="i-lucide-file-text size-4 shrink-0"
            />
            {{ t('RELACIONAMENTOS_CARTEIRA.GAVETA.RODAPE.VER_PDF') }}
          </button>
        </dt>
        <dd
          class="grid grid-cols-[5.5rem_minmax(0,1fr)] items-baseline m-0 text-base leading-5 gap-x-2 tabular-nums sm:leading-6"
        >
          <span class="text-sm text-n-slate-11">{{ tp('NO_CADASTRO') }}</span>
          <span data-valor="cadastro" class="break-words text-n-slate-11">
            {{ linha.noCadastro }}
          </span>
          <span class="text-sm text-n-slate-11">{{ tp('NO_PDF') }}</span>
          <span
            data-valor="pdf"
            class="font-semibold break-words text-n-slate-12"
          >
            <template v-for="(pedaco, i) in linha.pedacos" :key="i">
              <mark v-if="pedaco.difere" :class="MARCA">{{
                pedaco.texto
              }}</mark>
              <span v-else>{{ pedaco.texto }}</span>
            </template>
          </span>
        </dd>
      </div>
    </dl>
    <div v-else-if="verPdf" class="flex items-center min-h-11">
      <button
        type="button"
        data-carteira="ver-pdf-do-aviso"
        class="text-base"
        :class="LINK"
        @click="emit('verPdf')"
      >
        <span aria-hidden="true" class="i-lucide-file-text size-4 shrink-0" />
        {{ t('RELACIONAMENTOS_CARTEIRA.GAVETA.RODAPE.VER_PDF') }}
      </button>
    </div>
    <Button
      v-if="usarAqui"
      slate
      faded
      size="lg"
      class="w-full sm:w-auto sm:self-start"
      data-carteira="usar-o-pdf-no-aviso"
      :is-loading="ocupado"
      :label="t('RELACIONAMENTOS_CARTEIRA.GAVETA.RODAPE.USAR_O_PDF')"
      @click="emit('usar')"
    />
  </section>
</template>
