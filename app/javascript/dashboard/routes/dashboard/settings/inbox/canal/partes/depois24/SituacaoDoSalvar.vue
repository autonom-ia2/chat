<script setup>
// #3669 — o que aconteceu com o último "salva na hora" desta parte: salvando, salvo (com Desfazer), desfeito ou não salvou
// (com Tentar de novo, mantendo o que a pessoa escolheu).
defineProps({
  // '', 'salvando', 'salvo', 'desfeito' ou 'erro'.
  situacao: { type: String, default: '' },
  podeDesfazer: { type: Boolean, default: false },
  // A frase do erro, quando "o que você escolheu" não serve (um texto escrito num campo, por exemplo).
  textoDoErro: { type: String, default: '' },
});
const emit = defineEmits(['desfazer', 'tentar']);
</script>

<template>
  <div
    aria-live="polite"
    class="flex items-center"
    :class="situacao ? 'min-h-11' : ''"
  >
    <p
      v-if="situacao === 'salvando'"
      class="flex items-center gap-2 m-0 text-sm text-n-slate-11"
    >
      <span
        class="i-lucide-loader-circle animate-spin motion-reduce:animate-none size-4"
        aria-hidden="true"
      />
      {{ $t('CANAL_24H.SALVO.SALVANDO') }}
    </p>
    <p
      v-else-if="situacao === 'salvo' || situacao === 'desfeito'"
      data-salvo
      class="flex flex-wrap items-center gap-3 m-0 text-sm"
    >
      <span class="flex items-center gap-1 font-semibold text-n-teal-11">
        <span class="i-lucide-check size-4" aria-hidden="true" />
        {{
          situacao === 'salvo'
            ? $t('CANAL_24H.SALVO.SALVO')
            : $t('CANAL_24H.SALVO.DESFEITO')
        }}
      </span>
      <button
        v-if="situacao === 'salvo' && podeDesfazer"
        data-desfazer
        type="button"
        class="p-0 font-semibold underline min-h-11 text-n-blue-11 underline-offset-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
        @click="emit('desfazer')"
      >
        {{ $t('CANAL_24H.SALVO.DESFAZER') }}
      </button>
    </p>
    <p
      v-else-if="situacao === 'erro'"
      data-nao-salvou
      role="alert"
      class="flex flex-wrap items-center gap-3 m-0 text-sm text-n-slate-12"
    >
      <span class="flex items-center gap-1">
        <span
          class="i-lucide-circle-alert size-4 text-n-ruby-11"
          aria-hidden="true"
        />
        {{ textoDoErro || $t('CANAL_24H.SALVO.NAO_SALVOU') }}
      </span>
      <button
        data-tentar
        type="button"
        class="p-0 font-semibold underline min-h-11 text-n-blue-11 underline-offset-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
        @click="emit('tentar')"
      >
        {{ $t('CANAL_24H.SALVO.TENTAR') }}
      </button>
    </p>
  </div>
</template>
