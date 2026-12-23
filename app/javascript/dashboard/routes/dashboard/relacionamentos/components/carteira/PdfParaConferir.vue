<script setup>
import { useId, useTemplateRef } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import { CASOS } from '../../carteira/pdfParaConferir';
import CadastroEPdf from './CadastroEPdf.vue';

// #4066 — o aviso do topo da gaveta quando o PDF guardado está diferente do
// cadastro: o que houve, os dois valores (CadastroEPdf.vue) e "Ver PDF". Os
// botões que resolvem ficam no rodapé da gaveta; só quando ele é do dia
// (`usarAqui`, carteira/rodapeDoSeguro.js) "Usar o que está no PDF" vem aqui
// dentro, cinza. `verPdf` falso: o rodapé já tem "Ver PDF".
// `soODocumento`: o segurado é outro, e o nome no PDF não mostra a diferença.
//   aviso: { caso, segurado, soODocumento, mudancas: [{ campo, antes, noPdf }] }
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

const { t } = useI18n();
const idDoTitulo = useId();
const titulo = useTemplateRef('titulo');
const tp = chave => t(`RELACIONAMENTOS_CARTEIRA.PDF.CONFERIR.${chave}`);
const doCaso = chave => tp(`${props.aviso.caso.toUpperCase()}.${chave}`);

const nomeDoCampo = campo =>
  t(`RELACIONAMENTOS_CARTEIRA.CAMPOS.${campo.toUpperCase()}`);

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
        {{ doCaso(aviso.soODocumento ? 'APOIO_DO_DOCUMENTO' : 'APOIO') }}
      </p>
    </div>
    <dl
      v-if="aviso.mudancas.length"
      class="m-0 border divide-y rounded-xl bg-n-solid-1 border-n-weak divide-n-weak"
    >
      <div
        v-for="(linha, indice) in aviso.mudancas"
        :key="linha.campo"
        :data-mudanca="linha.campo"
        class="flex flex-col gap-2 px-3 py-2 sm:px-4 sm:py-3"
      >
        <dt
          class="flex items-center justify-between text-sm font-medium text-n-slate-12"
        >
          {{ nomeDoCampo(linha.campo) }}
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
        <CadastroEPdf
          :campo="linha.campo"
          :antes="linha.antes"
          :no-pdf="linha.noPdf"
          :marcar="aviso.caso !== CASOS.OUTRO"
        />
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
