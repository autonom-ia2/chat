<script setup>
// #3669 — o que é raro fica recolhido: "Mais opções" abre e fecha no lugar, sem levar a pessoa para outra tela.
// Quem abre decide o que aparece (v-if no conteúdo); este botão só diz se está aberto, para o leitor de tela também.
defineProps({
  rotulo: { type: String, required: true },
  // O que fica escondido, em poucas palavras ("Encerrar, escrever depois…"), para a pessoa saber se vale abrir.
  resumo: { type: String, default: '' },
  controla: { type: String, default: undefined },
  // Aberto e sem recolher (um erro à vista lá dentro): sem a seta, o botão não promete o que não faz.
  fixo: { type: Boolean, default: false },
});

const aberto = defineModel({ type: Boolean, default: false });
</script>

<template>
  <button
    type="button"
    class="flex items-center w-full gap-3 px-0 py-2 text-start rounded-xl min-h-12 group focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
    :aria-expanded="aberto"
    :aria-controls="controla"
    :aria-disabled="fixo || undefined"
    data-mais-opcoes
    @click="fixo || (aberto = !aberto)"
  >
    <span class="flex flex-col flex-1 min-w-0">
      <span
        class="text-base font-semibold"
        :class="
          fixo ? 'text-n-slate-12' : 'text-n-blue-11 group-hover:text-n-blue-12'
        "
      >
        {{ rotulo }}
      </span>
      <span v-if="resumo && !aberto" class="text-sm text-n-slate-11">
        {{ resumo }}
      </span>
    </span>
    <span
      v-if="!fixo"
      class="size-5 shrink-0 text-n-blue-11 transition-transform motion-reduce:transition-none i-lucide-chevron-down"
      :class="aberto && 'rotate-180'"
      aria-hidden="true"
    />
  </button>
</template>
