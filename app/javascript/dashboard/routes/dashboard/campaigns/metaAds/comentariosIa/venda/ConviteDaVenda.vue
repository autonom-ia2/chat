<script setup>
// Vender na conversa (#4010): uma pergunta e um botão, com o post em dia ("Quer vender por aqui?", "Quer saber na hora…?").
defineProps({
  texto: { type: String, required: true },
  botao: { type: String, required: true },
});
const emit = defineEmits(['tocar']);
</script>

<template>
  <section
    class="flex items-center gap-3 rounded-2xl bg-n-solid-1 p-4 ring-1 ring-inset ring-n-weak md:p-6"
  >
    <p
      class="m-0 min-w-0 flex-1 text-base font-medium leading-6 text-n-slate-12"
    >
      {{ texto }}
    </p>
    <button
      type="button"
      class="min-h-11 shrink-0 rounded-xl border-0 bg-n-blue-3 px-4 text-base font-medium text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11 dark:text-n-blue-11"
      @click="emit('tocar')"
    >
      {{ botao }}
    </button>
  </section>
</template>
