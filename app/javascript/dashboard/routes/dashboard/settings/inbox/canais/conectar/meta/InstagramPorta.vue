<script setup>
// #3911 — a porta do Instagram: com conectar_meta_novo ligada, a jornada nova (Conectar › Quem atende › Pronto);
// desligada, a tela de sempre. Como as portas do WhatsApp, nada aparece antes de a conta chegar, e se ela não chega a
// tela diz isso e busca de novo.
import { computed, onMounted, ref } from 'vue';
import { useRoute } from 'vue-router';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import Instagram from '../../../channels/Instagram.vue';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import ConectarInstagram from './ConectarInstagram.vue';
import { FLAG_DA_META, useFlagLigada } from '../jornada';

const route = useRoute();
const store = useStore();
const getAccount = useMapGetter('accounts/getAccount');
const contaCarregada = computed(
  () => !!getAccount.value(Number(route.params.accountId))?.features
);
const ligada = useFlagLigada();
const { isMetaInboxCreationDisabled, isCloudFeatureEnabled } = useAccount();
// Com o cadastro assistido (instagram_assisted_onboarding), a conta entra como testadora do aplicativo: esse caminho só
// existe na tela de sempre, que continua sendo a dela.
const nova = computed(
  () =>
    ligada(FLAG_DA_META) &&
    !isCloudFeatureEnabled(FEATURE_FLAGS.INSTAGRAM_ASSISTED_ONBOARDING)
);
// As mesmas condições da tela de sempre (`channels/Instagram.vue`).
const foraDoAr = computed(
  () =>
    !!isMetaInboxCreationDisabled.value ||
    !isCloudFeatureEnabled(FEATURE_FLAGS.CHANNEL_INSTAGRAM)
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
    <ConectarInstagram v-if="nova" :fora-do-ar="foraDoAr" />
    <Instagram v-else />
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
