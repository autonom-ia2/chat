<script setup>
// #3651 PR 2 — a porta do WhatsApp oficial: com conectar_whatsapp_oficial_novo ligada, a jornada nova (Conectar › Quem
// atende › Pronto) com o Facebook como caminho principal e, em "Conectar de outro jeito", os dados da Meta e a Twilio;
// desligada, as telas de sempre. O endereço (?provider=) diz qual: sem ele, o Facebook. Onde o Facebook não existe (a
// instalação sem o aplicativo, ou a Meta não liberou), o principal são os dados da Meta. Como a porta do celular, nada
// aparece antes de a conta chegar, e se ela não chega a tela diz isso e busca de novo.
import { computed, onMounted, ref } from 'vue';
import { useRoute } from 'vue-router';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import Whatsapp from '../../channels/Whatsapp.vue';
import ConectarPeloFacebook from './ConectarPeloFacebook.vue';
import ConectarComDadosDaMeta from './ConectarComDadosDaMeta.vue';
import ConectarTwilio from './ConectarTwilio.vue';
import AvisoDaJornada from './AvisoDaJornada.vue';
import BotaoDaJornada from './BotaoDaJornada.vue';
import { FLAG_DO_OFICIAL, useConectarWhatsappNovo } from './jornada';

const route = useRoute();
const store = useStore();
const getAccount = useMapGetter('accounts/getAccount');
const contaCarregada = computed(
  () => !!getAccount.value(Number(route.params.accountId))?.features
);
const nova = useConectarWhatsappNovo(FLAG_DO_OFICIAL);
const {
  isCloudFeatureEnabled,
  isOnChatwootCloud,
  isMetaInboxCreationDisabled,
} = useAccount();

// As mesmas condições do `channels/Whatsapp.vue` e do Adicionar canal.
const temFacebook = computed(() => {
  const app = window.chatwootConfig?.whatsappAppId;
  return (
    !!app &&
    app !== 'none' &&
    (!isOnChatwootCloud.value ||
      isCloudFeatureEnabled(FEATURE_FLAGS.WHATSAPP_EMBEDDED_SIGNUP_FLOW))
  );
});
const foraDoAr = computed(() => !!isMetaInboxCreationDisabled.value);

// 'facebook' | 'meta' | 'twilio' | 'antiga' (outro provedor, como o 360dialog: a tela de sempre).
const tela = computed(() => {
  const provider = route.query.provider;
  if (provider === 'twilio') return 'twilio';
  if (provider === 'whatsapp_manual') return 'meta';
  if (provider && provider !== 'whatsapp') return 'antiga';
  if (foraDoAr.value) return 'facebook';
  return temFacebook.value ? 'facebook' : 'meta';
});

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
    <Whatsapp v-if="!nova || tela === 'antiga'" />
    <ConectarPeloFacebook
      v-else-if="tela === 'facebook'"
      :fora-do-ar="foraDoAr"
    />
    <ConectarComDadosDaMeta
      v-else-if="tela === 'meta'"
      :com-facebook="temFacebook && !foraDoAr"
      :fora-do-ar="foraDoAr"
    />
    <ConectarTwilio v-else :com-facebook="temFacebook && !foraDoAr" />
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
