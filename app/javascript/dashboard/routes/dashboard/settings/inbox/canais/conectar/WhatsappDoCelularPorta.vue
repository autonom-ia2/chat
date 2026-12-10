<script setup>
// #3651 — a porta do formulário do WhatsApp do celular: com conectar_whatsapp_novo ligada, a jornada nova (Conectar ›
// Quem atende › Pronto); desligada, o formulário de sempre. Nada aparece antes de a conta chegar (F5): sem a conta não
// dá para saber a flag, e o formulário antigo piscaria antes do novo.
import { computed } from 'vue';
import { useRoute } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import WhatsappApi from '../../channels/WhatsappApi.vue';
import ConectarNumero from './ConectarNumero.vue';
import { useConectarWhatsappNovo } from './jornada';

const route = useRoute();
const getAccount = useMapGetter('accounts/getAccount');
const contaCarregada = computed(
  () => !!getAccount.value(Number(route.params.accountId))?.features
);
const nova = useConectarWhatsappNovo();
</script>

<template>
  <template v-if="contaCarregada">
    <ConectarNumero v-if="nova" />
    <WhatsappApi v-else />
  </template>
</template>
