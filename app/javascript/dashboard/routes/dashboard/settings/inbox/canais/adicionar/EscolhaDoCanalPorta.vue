<script setup>
// #3649 — a porta da escolha do canal: com adicionar_canal_novo ligada, a tela nova; desligada, a grade de sempre.
// Nada aparece antes de a conta chegar (F5): sem a conta não dá para saber a flag, e a grade antiga, montada por engano,
// apagaria o ?oauth_error do endereço antes de a tela nova mostrar o aviso.
import { computed } from 'vue';
import { useRoute } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import AdicionarCanalPage from './AdicionarCanalPage.vue';
import ChannelList from '../../ChannelList.vue';
import { useAdicionarCanalNovo } from './useAdicionarCanalNovo';

const route = useRoute();
const getAccount = useMapGetter('accounts/getAccount');
const contaCarregada = computed(
  () => !!getAccount.value(Number(route.params.accountId))?.features
);
const telaNova = useAdicionarCanalNovo();
</script>

<template>
  <template v-if="contaCarregada">
    <AdicionarCanalPage v-if="telaNova" />
    <ChannelList v-else />
  </template>
</template>
