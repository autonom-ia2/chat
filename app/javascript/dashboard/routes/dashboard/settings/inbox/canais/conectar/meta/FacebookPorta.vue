<script setup>
// #3911 — a porta do Facebook: com conectar_facebook_novo ligada, a jornada nova (Conectar › Quem atende › Pronto);
// desligada, a tela de sempre. Como a porta do Instagram, nada aparece antes de a conta chegar, e se ela não chega a tela
// diz isso e busca de novo.
import { computed, onMounted, ref } from 'vue';
import { useRoute } from 'vue-router';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import Facebook from '../../../channels/Facebook.vue';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import { FLAG_DO_FACEBOOK, useFlagLigada } from '../jornada';
import ConectarFacebook from './ConectarFacebook.vue';

const route = useRoute();
const store = useStore();
const getAccount = useMapGetter('accounts/getAccount');
const contaCarregada = computed(
  () => !!getAccount.value(Number(route.params.accountId))?.features
);
const { isMetaInboxCreationDisabled, isCloudFeatureEnabled } = useAccount();
const ligada = useFlagLigada();
const nova = computed(() => ligada(FLAG_DO_FACEBOOK));
// As mesmas condições da escolha do canal (`catalogoDeCanais`), mais a pausa de canais novos da Meta.
const foraDoAr = computed(
  () =>
    !!isMetaInboxCreationDisabled.value ||
    !isCloudFeatureEnabled(FEATURE_FLAGS.CHANNEL_FACEBOOK) ||
    !window.chatwootConfig?.fbAppId
);

const buscando = ref(!contaCarregada.value);
const buscarConta = async () => {
  buscando.value = true;
  await store.dispatch('accounts/get', { silent: true });
  buscando.value = false;
};
onMounted(() => {
  if (!contaCarregada.value) buscarConta();
});
</script>

<template>
  <template v-if="contaCarregada">
    <ConectarFacebook v-if="nova" :fora-do-ar="foraDoAr" />
    <Facebook v-else />
  </template>
  <div v-else-if="!buscando" class="w-full max-w-xl p-5 mx-auto mt-10">
    <AvisoDaJornada
      data-conta-nao-carregou
      alerta
      :titulo="$t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.CONTA_NAO_CARREGOU.TEXTO')"
    >
      <template #acoes>
        <BotaoDaJornada
          data-buscar-conta
          icone="i-lucide-refresh-cw"
          :rotulo="
            $t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.CONTA_NAO_CARREGOU.BOTAO')
          "
          @click="buscarConta"
        />
      </template>
    </AvisoDaJornada>
  </div>
</template>
