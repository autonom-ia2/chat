<script setup>
// #3703 PR 2 — o aviso de que a próxima senha errada faz a tela parar de tentar (para o Aggilizador não bloquear a
// corretora). A mesma caixa na conexão que já cotava e na primeira conexão.
defineProps({
  texto: { type: String, required: true },
});
</script>

<template>
  <p
    data-aviso-bloqueio
    class="flex items-start gap-2 p-3 m-0 text-sm rounded-xl bg-n-amber-2 text-n-slate-12 ring-1 ring-inset ring-n-amber-6"
  >
    <span
      aria-hidden="true"
      class="i-lucide-triangle-alert size-4 mt-0.5 shrink-0 text-n-amber-11"
    />
    {{ texto }}
  </p>
</template>
