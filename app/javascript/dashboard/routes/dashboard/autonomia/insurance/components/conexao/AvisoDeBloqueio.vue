<script setup>
// #3703 PR 2 — o aviso de que a próxima recusa faz a tela parar de tentar (para o Aggilizador não bloquear a
// corretora). O mesmo texto e o mesmo ícone nas duas jornadas. Sozinho, é uma caixa âmbar; dentro do cartão da recusa
// (`embutido`), vira a última linha dele, para a pessoa ver um cartão só, não dois empilhados.
defineProps({
  texto: { type: String, required: true },
  embutido: { type: Boolean, default: false },
});
</script>

<template>
  <p
    data-aviso-bloqueio
    class="flex items-start gap-2 m-0 text-sm text-n-slate-12"
    :class="
      embutido
        ? 'pt-3 mt-1 border-0 border-t border-solid border-n-ruby-6'
        : 'p-3 rounded-xl bg-n-amber-2 ring-1 ring-inset ring-n-amber-6'
    "
  >
    <span
      aria-hidden="true"
      class="i-lucide-triangle-alert size-4 mt-0.5 shrink-0 text-n-amber-11"
    />
    {{ texto }}
  </p>
</template>
