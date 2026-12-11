<script setup>
// #3669 — "Salvo · Desfazer": o que a escolha (chave, opção) salvou na hora, com o caminho de volta. Anuncia ao leitor
// de tela o que foi salvo.
defineProps({
  texto: { type: String, required: true },
  desfazendo: { type: Boolean, default: false },
  // Nem tudo tem volta pela tela (o texto do modelo da Meta, por exemplo): aí só o "Salvo".
  podeDesfazer: { type: Boolean, default: true },
});

const emit = defineEmits(['desfazer']);
</script>

<template>
  <p
    class="flex flex-wrap items-center m-0 text-sm gap-x-3 text-n-teal-11"
    role="status"
    data-salvo
  >
    <span class="inline-flex items-center gap-1.5 font-medium">
      <span class="i-lucide-check size-4 shrink-0" aria-hidden="true" />
      {{ texto }}
    </span>
    <button
      v-if="podeDesfazer"
      type="button"
      data-desfazer
      :disabled="desfazendo"
      class="inline-flex items-center px-1 font-medium underline rounded-md min-h-11 underline-offset-4 text-n-blue-11 hover:text-n-blue-12 disabled:opacity-60 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
      @click="emit('desfazer')"
    >
      {{ $t('HORARIO_DO_CANAL.PARTE.DESFAZER') }}
    </button>
  </p>
</template>
