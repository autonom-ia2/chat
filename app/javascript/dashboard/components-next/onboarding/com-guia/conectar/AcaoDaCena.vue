<script setup>
import { inject, ref } from 'vue';

// O botão principal da cena: no computador, dentro dela; no celular, no painel
// do Guia, perto do polegar.
const painel = inject('acaoNoPainel', ref(null));
</script>

<template>
  <Teleport v-if="painel" :to="painel">
    <slot />
  </Teleport>
  <div class="mt-6 hidden flex-wrap gap-3 md:flex">
    <slot />
  </div>
</template>
