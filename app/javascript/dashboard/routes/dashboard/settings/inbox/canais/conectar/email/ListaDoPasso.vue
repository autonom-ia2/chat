<script setup>
// #3793 — a lista de um passo do guia: cada item numerado (ou com marcador, no resumo), com o botão que abre a tela
// certa do console e o campo de copiar quando há um valor para levar até lá.
import CampoDeCopiar from './CampoDeCopiar.vue';

defineProps({
  // [{ texto, link?: { href, rotulo }, copiar?: valor }]
  itens: { type: Array, required: true },
  marcadores: { type: Boolean, default: false },
});
</script>

<template>
  <ol
    class="flex flex-col p-0 m-0 list-none"
    :class="marcadores ? 'gap-3' : 'gap-5'"
  >
    <li
      v-for="(item, indice) in itens"
      :key="indice"
      data-item-do-passo
      class="flex gap-4"
    >
      <span
        v-if="marcadores"
        class="mt-2.5 ms-2 rounded-full shrink-0 size-2 bg-n-slate-10"
        aria-hidden="true"
      />
      <span
        v-else
        class="grid text-sm font-semibold rounded-full shrink-0 place-items-center size-8 bg-n-alpha-2 text-n-slate-12"
        aria-hidden="true"
      >
        {{ indice + 1 }}
      </span>
      <div
        class="flex flex-col flex-1 min-w-0 gap-3"
        :class="marcadores ? '' : 'pt-1'"
      >
        <p class="m-0 text-base leading-relaxed text-n-slate-12">
          {{ item.texto }}
        </p>
        <a
          v-if="item.link"
          data-abrir-console
          :href="item.link.href"
          target="_blank"
          rel="noopener noreferrer"
          class="inline-flex items-center self-start justify-center gap-2 px-5 text-base font-semibold transition min-h-12 rounded-xl bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
        >
          {{ item.link.rotulo }}
          <span
            class="i-lucide-external-link size-4 shrink-0"
            aria-hidden="true"
          />
        </a>
        <CampoDeCopiar v-if="item.copiar" :valor="item.copiar" />
      </div>
    </li>
  </ol>
</template>
