<script setup>
// As linhas de Cuidar dos comentários embaixo do alto (#4059): quem comentou, o que houve e o comentário, ou um grupo com o que ele
// diz. A linha inteira é o botão. Com `acaoSeparada`, a ação não é "Responder": fica num botão próprio.
defineProps({
  // [{ id, titulo } ou { id, quem, quando, fala, telefone }], com `botao`, o que a linha faz (vazio, a linha não abre nada) e `href`, quando ela
  // abre a rede.
  linhas: { type: Array, required: true },
  acaoSeparada: { type: Boolean, default: false },
});
const emit = defineEmits(['tocar']);
const PONTO = '·';
const elemento = (linha, separada) => {
  if (!linha.botao || separada) return 'div';
  return linha.href ? 'a' : 'button';
};
</script>

<template>
  <div
    class="flex flex-col divide-x-0 divide-y divide-solid divide-n-weak rounded-2xl bg-n-solid-1 px-4 ring-1 ring-inset ring-n-weak md:px-6"
  >
    <component
      :is="elemento(linha, acaoSeparada)"
      v-for="linha in linhas"
      :key="linha.id"
      :type="elemento(linha, acaoSeparada) === 'button' ? 'button' : undefined"
      :href="linha.href || undefined"
      :target="linha.href ? '_blank' : undefined"
      :rel="linha.href ? 'noopener noreferrer' : undefined"
      :data-ia-linha="linha.id"
      class="flex min-h-20 w-full items-center gap-4 rounded-none border-0 bg-transparent px-0 py-3 text-start no-underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
      @click="linha.botao && !acaoSeparada && emit('tocar', linha)"
    >
      <span class="flex min-w-0 flex-1 flex-col gap-1">
        <span
          v-if="linha.titulo"
          class="text-base font-medium leading-6 text-n-slate-12"
        >
          {{ linha.titulo }}
        </span>
        <template v-else>
          <span class="break-words text-sm leading-5 text-n-slate-11">
            {{ linha.quem }}
            <template v-if="linha.quando">
              {{ PONTO }}
              <span class="whitespace-nowrap">{{ linha.quando }}</span>
            </template>
          </span>
          <span
            class="line-clamp-2 break-words text-base font-medium leading-6 text-n-slate-12"
          >
            {{ linha.fala }}
            <span v-if="linha.telefone" class="whitespace-nowrap">
              {{ PONTO }} {{ linha.telefone }}
            </span>
          </span>
          <button
            v-if="acaoSeparada && linha.botao"
            type="button"
            class="inline-flex min-h-11 items-center self-start rounded-lg border-0 bg-transparent px-0 text-base font-medium text-n-blue-11 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11 sm:hidden"
            @click="emit('tocar', linha)"
          >
            {{ linha.botao }}
          </button>
        </template>
      </span>
      <button
        v-if="acaoSeparada && linha.botao"
        type="button"
        class="hidden min-h-11 shrink-0 items-center rounded-lg border-0 bg-transparent px-0 text-base font-medium text-n-blue-11 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11 sm:inline-flex"
        @click="emit('tocar', linha)"
      >
        {{ linha.botao }}
      </button>
      <span
        v-else-if="linha.botao"
        class="inline-flex shrink-0 items-center gap-2 text-base font-medium text-n-blue-11"
      >
        <span class="sr-only sm:not-sr-only">{{ linha.botao }}</span>
        <span class="i-lucide-chevron-right size-5" aria-hidden="true" />
      </span>
    </component>
    <slot />
  </div>
</template>
