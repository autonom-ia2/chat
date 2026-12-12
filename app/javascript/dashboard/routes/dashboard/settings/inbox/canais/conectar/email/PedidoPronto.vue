<script setup>
// #3793 PR 5 — o pedido para quem administra (a aprovação da Microsoft, a liberação do Google Workspace): o texto pronto,
// que a pessoa manda pelo WhatsApp dela ou copia para onde quiser. Ninguém precisa mandar senha.
import { onBeforeUnmount, ref } from 'vue';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import { linkDoWhatsapp } from './emailDaJornada';

const props = defineProps({
  texto: { type: String, required: true },
  // O que a prévia mostra, quando o texto inteiro não cabe bem nela (um link longo). Vazio: o próprio texto.
  previa: { type: String, default: '' },
});

const copiado = ref('');
let volta;
let saiu = false;
const copiar = async () => {
  let copiou = true;
  try {
    await copyTextToClipboard(props.texto);
  } catch {
    copiou = false;
  }
  if (saiu) return;
  copiado.value = copiou ? 'COPIADO' : 'NAO_COPIOU';
  clearTimeout(volta);
  volta = setTimeout(() => {
    copiado.value = '';
  }, 3000);
};
onBeforeUnmount(() => {
  saiu = true;
  clearTimeout(volta);
});

const BOTAO =
  'inline-flex items-center justify-center gap-2 px-5 text-base font-semibold transition min-h-12 rounded-xl focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11';
</script>

<template>
  <div data-pedido-pronto class="flex flex-col gap-3">
    <figure
      class="flex flex-col gap-2 p-4 m-0 rounded-2xl bg-n-alpha-1 ring-1 ring-inset ring-n-weak"
    >
      <figcaption class="text-sm font-semibold text-n-slate-11">
        {{ $t('CONECTAR_EMAIL.PEDIDO.PREVIA') }}
      </figcaption>
      <p
        data-texto-do-pedido
        class="m-0 text-base leading-relaxed whitespace-pre-line break-words text-n-slate-12"
      >
        {{ previa || texto }}
      </p>
    </figure>
    <div class="flex flex-col gap-2 sm:flex-row sm:flex-wrap">
      <a
        data-mandar-whatsapp
        :href="linkDoWhatsapp(texto)"
        target="_blank"
        rel="noopener noreferrer"
        class="bg-n-brand text-white hover:brightness-110"
        :class="[BOTAO]"
      >
        <span class="i-lucide-message-circle size-5" aria-hidden="true" />
        {{ $t('CONECTAR_EMAIL.PEDIDO.MANDAR_WHATSAPP') }}
      </a>
      <button
        type="button"
        data-copiar-pedido
        class="bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 hover:bg-n-alpha-2"
        :class="[BOTAO]"
        @click="copiar"
      >
        <span
          class="size-5"
          :class="copiado === 'COPIADO' ? 'i-lucide-check' : 'i-lucide-copy'"
          aria-hidden="true"
        />
        {{
          copiado === 'COPIADO'
            ? $t('CONECTAR_EMAIL.PEDIDO.COPIADO')
            : $t('CONECTAR_EMAIL.PEDIDO.COPIAR')
        }}
      </button>
    </div>
    <p
      v-if="copiado === 'NAO_COPIOU'"
      role="status"
      class="m-0 text-sm text-n-ruby-11"
    >
      {{ $t('CONECTAR_EMAIL.GUIA.NAO_COPIOU') }}
    </p>
    <p class="flex items-center gap-2 m-0 text-sm text-n-slate-11">
      <span class="i-lucide-lock size-4 shrink-0" aria-hidden="true" />
      {{ $t('CONECTAR_EMAIL.PEDIDO.SEM_SENHA') }}
    </p>
  </div>
</template>
