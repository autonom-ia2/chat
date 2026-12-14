<script setup>
// #3793 PR 5 — um valor para colar no Google ou na Microsoft (o endereço de retorno), com o botão de copiar ao lado. O
// valor fica escrito inteiro e pode ser selecionado: se o navegador bloquear a cópia, a frase diz para copiar à mão.
import { onBeforeUnmount, ref } from 'vue';
import { copyTextToClipboard } from 'shared/helpers/clipboard';

const props = defineProps({
  valor: { type: String, required: true },
  rotulo: { type: String, default: '' },
});

// '' | 'COPIADO' | 'NAO_COPIOU'
const resultado = ref('');
let volta;
let saiu = false;
const copiar = async () => {
  let copiou = true;
  try {
    await copyTextToClipboard(props.valor);
  } catch {
    copiou = false;
  }
  if (saiu) return;
  resultado.value = copiou ? 'COPIADO' : 'NAO_COPIOU';
  clearTimeout(volta);
  volta = setTimeout(() => {
    resultado.value = '';
  }, 3000);
};
onBeforeUnmount(() => {
  saiu = true;
  clearTimeout(volta);
});
</script>

<template>
  <div data-campo-de-copiar class="flex flex-col gap-1.5">
    <div
      class="flex flex-col gap-2 p-2 rounded-xl bg-n-alpha-1 ring-1 ring-inset ring-n-weak sm:flex-row sm:items-center"
    >
      <code
        data-valor
        :aria-label="rotulo || undefined"
        class="flex-1 min-w-0 px-2 py-1.5 font-mono text-sm break-all select-all text-n-slate-12"
      >
        {{ valor }}
      </code>
      <button
        type="button"
        data-copiar
        class="inline-flex items-center justify-center gap-2 px-4 text-sm font-semibold transition min-h-11 rounded-lg shrink-0 bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
        @click="copiar"
      >
        <span
          class="size-4"
          :class="resultado === 'COPIADO' ? 'i-lucide-check' : 'i-lucide-copy'"
          aria-hidden="true"
        />
        {{
          resultado === 'COPIADO'
            ? $t('CONECTAR_EMAIL.GUIA.COPIADO')
            : $t('CONECTAR_EMAIL.GUIA.COPIAR')
        }}
      </button>
    </div>
    <p
      v-if="resultado === 'NAO_COPIOU'"
      role="status"
      class="m-0 text-sm text-n-ruby-11"
    >
      {{ $t('CONECTAR_EMAIL.GUIA.NAO_COPIOU') }}
    </p>
    <span v-else-if="resultado" role="status" class="sr-only">
      {{ $t('CONECTAR_EMAIL.GUIA.COPIADO') }}
    </span>
  </div>
</template>
