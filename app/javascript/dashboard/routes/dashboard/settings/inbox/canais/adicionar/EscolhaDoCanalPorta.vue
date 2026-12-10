<script setup>
// #3649 — a porta da escolha do canal: com adicionar_canal_novo ligada, a tela nova; desligada, a grade de sempre.
import AdicionarCanalPage from './AdicionarCanalPage.vue';
import ChannelList from '../../ChannelList.vue';
import { useAdicionarCanalNovo } from './useAdicionarCanalNovo';

const telaNova = useAdicionarCanalNovo();
</script>

<template>
  <AdicionarCanalPage v-if="telaNova" />
  <ChannelList v-else />
</template>
