<script setup>
// #3911 — a volta do login do Instagram com o canal novo cai em "agentes" (`settings_inboxes_add_agents`, o endereço
// que o servidor monta). Com conectar_meta_novo ligada e um canal do Instagram, essa volta segue para Quem atende da
// jornada nova; o resto (outros canais, flag desligada, cadastro assistido) fica na tela de sempre. Enquanto a conta não
// chega, a tela não decide (a de sempre piscaria antes de ir para a nova) e diz que está abrindo o canal. Com a jornada
// ligada, espera também o canal. Se a conta não vier, fica a de sempre.
import { computed, onMounted, ref, watchEffect } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import AddAgents from '../../../AddAgents.vue';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import { ROTAS, ehInstagram } from '../jornada';
import { useInstagramNaJornada } from './useInstagramNaJornada';

const route = useRoute();
const router = useRouter();
const store = useStore();
const getAccount = useMapGetter('accounts/getAccount');
const getInbox = useMapGetter('inboxes/getInbox');
const nova = useInstagramNaJornada();

const contaCarregada = computed(
  () => !!getAccount.value(Number(route.params.accountId))?.features
);
const caixa = computed(() => {
  const achada = getInbox.value(Number(route.params.inbox_id));
  return achada?.id ? achada : null;
});
const buscouCanais = ref(!!caixa.value);
// A conta que não chega (a busca engole a falha) não pode deixar a tela em branco: tentou e não veio, fica a de sempre.
const buscouConta = ref(contaCarregada.value);
onMounted(async () => {
  if (!contaCarregada.value)
    store
      .dispatch('accounts/get', { silent: true })
      .catch(() => {})
      .finally(() => {
        buscouConta.value = true;
      });
  if (!caixa.value) {
    await store.dispatch('inboxes/get');
    buscouCanais.value = true;
  }
});

const vaiParaAJornada = computed(() => nova.value && ehInstagram(caixa.value));
// A flag desligada (ou o canal já conhecido) decide na hora: só a jornada ligada espera a lista de canais.
const decidiu = computed(
  () =>
    (contaCarregada.value || buscouConta.value) &&
    (!nova.value || caixa.value || buscouCanais.value)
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
  <div v-else class="w-full max-w-xl p-5 mx-auto mt-10">
    <AvisoDaJornada
      data-abrindo
      tom="azul"
      girando
      :titulo="$t('CANAIS_DE_ATENDIMENTO.CONECTAR.ABRINDO')"
    />
  </div>
</template>
