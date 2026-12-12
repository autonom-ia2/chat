<script setup>
// #3669 (régua de 11/12) — a linha "Ajustar" no pé de um cartão: o resumo do que está escolhido e, ao tocar, abre os
// ajustes logo abaixo do cartão. Os detalhes ficam recolhidos; a frente mostra só o estado e a chave.
import { useSoPodeVerOCanal } from './soPodeVerOCanal';

defineProps({
  titulo: { type: String, required: true },
  // Para quem só pode ver, "Ajustar…" promete o que ela não faz: a linha diz como está.
  tituloSoVer: { type: String, default: '' },
  resumo: { type: String, default: '' },
  // id da região que abre e fecha
  controla: { type: String, required: true },
});
const aberto = defineModel('aberto', { type: Boolean, default: false });
// Quem só pode ver não abre os ajustes (o fieldset trava o botão): a linha vira só o resumo do que está escolhido,
// sem seta, em vez de um botão apagado ou de um formulário inteiro de controles travados.
const soPodeVer = useSoPodeVerOCanal();
</script>

<template>
  <div
    v-if="soPodeVer"
    data-resumo-ajustar
    class="flex items-center gap-3 py-2"
  >
    <span
      class="grid shrink-0 rounded-lg size-9 place-items-center bg-n-alpha-2 text-n-slate-11"
      aria-hidden="true"
    >
      <span class="i-lucide-sliders-horizontal size-4" />
    </span>
    <span class="flex flex-col flex-1 min-w-0">
      <span class="text-sm font-semibold text-n-slate-12">
        {{ tituloSoVer || titulo }}
      </span>
      <span v-if="resumo" class="text-sm text-n-slate-11">
        {{ resumo }}
      </span>
    </span>
  </div>
  <button
    v-else
    type="button"
    data-botao-ajustar
    :aria-expanded="aberto"
    :aria-controls="controla"
    class="flex items-center w-[calc(100%+1.5rem)] gap-3 px-3 py-2 -mx-3 text-left rounded-xl min-h-11 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
    @click="aberto = !aberto"
  >
    <span
      class="grid shrink-0 rounded-lg size-9 place-items-center bg-n-alpha-2 text-n-slate-11"
      aria-hidden="true"
    >
      <span class="i-lucide-sliders-horizontal size-4" />
    </span>
    <span class="flex flex-col flex-1 min-w-0">
      <span class="text-sm font-semibold text-n-slate-12">{{ titulo }}</span>
      <span v-if="resumo" class="text-sm text-n-slate-11">
        {{ resumo }}
      </span>
    </span>
    <span
      class="transition-transform i-lucide-chevron-down size-5 text-n-slate-11 shrink-0 motion-reduce:transition-none"
      :class="aberto ? 'rotate-180' : ''"
      aria-hidden="true"
    />
  </button>
</template>
