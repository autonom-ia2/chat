<script setup>
// #3651 — o botão das telas de conectar: o principal (um por tela, cheio) e o secundário (contorno), com 48 px de altura
// para o dedo. Com `para`, é um link do roteador; com `href`, um link comum (o e-mail pronto, #3762); sem eles, um botão.
// Carregando, não aceita outro toque. Rótulo longo (o nome de um canal) quebra em vez de vazar a largura.
import { computed } from 'vue';

const props = defineProps({
  rotulo: { type: String, required: true },
  secundario: { type: Boolean, default: false },
  para: { type: Object, default: null },
  href: { type: String, default: '' },
  icone: { type: String, default: '' },
  seta: { type: Boolean, default: false },
  carregando: { type: Boolean, default: false },
  tipo: { type: String, default: 'button' },
});

const visual = computed(() =>
  props.secundario
    ? 'bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 hover:bg-n-alpha-2'
    : 'bg-n-brand text-white hover:brightness-110'
);
</script>

<template>
  <component
    :is="para ? 'router-link' : href ? 'a' : 'button'"
    :to="para || undefined"
    v-bind="href && !para ? { href } : {}"
    :type="para || href ? undefined : tipo"
    :disabled="para || href ? undefined : carregando"
    :aria-busy="carregando || undefined"
    class="inline-flex items-center justify-center gap-2 px-5 text-base font-semibold text-center transition min-h-12 rounded-xl focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11 disabled:opacity-70"
    :class="visual"
  >
    <span
      v-if="carregando"
      class="i-lucide-loader-circle animate-spin motion-reduce:animate-none size-5 shrink-0"
      aria-hidden="true"
    />
    <span
      v-else-if="icone"
      class="size-5 shrink-0"
      :class="icone"
      aria-hidden="true"
    />
    <span class="min-w-0 [overflow-wrap:anywhere]">{{ rotulo }}</span>
    <span
      v-if="seta"
      class="i-lucide-arrow-right size-5 shrink-0 rtl:rotate-180"
      aria-hidden="true"
    />
  </component>
</template>
