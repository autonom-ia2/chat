<script setup>
// Uma mensagem do WhatsApp na cena: a do cliente à esquerda, a do agente à
// direita.
defineProps({
  quem: { type: String, required: true },
  texto: { type: String, required: true },
  doAgente: { type: Boolean, default: false },
  // No celular o nome só aparece quando ela precisa dele.
  nomeAVista: { type: Boolean, default: false },
});
</script>

<template>
  <p
    class="mb-0 w-fit max-w-[90%] whitespace-pre-line break-words rounded-2xl px-3 py-2 text-base text-n-slate-12 motion-safe:animate-fade-in-up md:max-w-[80%] md:px-4 md:py-3"
    :class="
      doAgente
        ? 'self-end bg-n-blue-3 rounded-ee'
        : 'self-start bg-n-slate-3 rounded-es dark:md:bg-n-solid-3'
    "
  >
    <small
      class="text-[0.8125rem] font-semibold text-n-slate-11 md:block"
      :class="nomeAVista ? 'block' : 'hidden'"
    >
      {{ quem }}
    </small>
    {{ texto }}
  </p>
</template>
