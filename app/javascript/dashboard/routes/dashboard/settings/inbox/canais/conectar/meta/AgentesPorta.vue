<script setup>
// #3911 — a volta do login do Instagram com o canal novo cai em "agentes" (`settings_inboxes_add_agents`, o endereço
// que o servidor monta). Com conectar_meta_novo ligada e um canal do Instagram, essa volta segue para Quem atende da
// jornada nova; o resto (outros canais, flag desligada) fica na tela de sempre. Enquanto a conta e o canal não chegam,
// a tela não decide: a de sempre piscaria antes de ir para a nova.
import { computed, onMounted, ref, watchEffect } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import AddAgents from '../../../AddAgents.vue';
import { FLAG_DA_META, ROTAS, ehInstagram, useFlagLigada } from '../jornada';

const route = useRoute();
const router = useRouter();
const store = useStore();
const getAccount = useMapGetter('accounts/getAccount');
const getInbox = useMapGetter('inboxes/getInbox');
const ligada = useFlagLigada();

const contaCarregada = computed(
  () => !!getAccount.value(Number(route.params.accountId))?.features
);
const caixa = computed(() => {
  const achada = getInbox.value(Number(route.params.inbox_id));
  return achada?.id ? achada : null;
});
const buscouCanais = ref(!!caixa.value);
onMounted(async () => {
  if (!contaCarregada.value)
    store.dispatch('accounts/get', { silent: true }).catch(() => {});
  if (!caixa.value) {
    await store.dispatch('inboxes/get');
    buscouCanais.value = true;
  }
});

const vaiParaAJornada = computed(
  () => ehInstagram(caixa.value) && ligada(FLAG_DA_META)
);
const decidiu = computed(
  () => contaCarregada.value && (caixa.value || buscouCanais.value)
);
watchEffect(() => {
  if (decidiu.value && vaiParaAJornada.value)
    router.replace({
      name: ROTAS.QUEM,
      params: {
        accountId: route.params.accountId,
        inbox_id: route.params.inbox_id,
      },
    });
});
</script>

<template>
  <AddAgents v-if="decidiu && !vaiParaAJornada" />
</template>
