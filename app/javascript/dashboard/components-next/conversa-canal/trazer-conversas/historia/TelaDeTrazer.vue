<script setup>
// #3326 — o painel aberto na aba Conexão da caixa.
import SnackbarContainer from 'dashboard/components/SnackbarContainer.vue';
</script>

<template>
  <div
    id="app"
    dir="ltr"
    class="flex w-full !h-screen overflow-hidden bg-n-background"
  >
    <router-view />
    <SnackbarContainer />
  </div>
</template>
