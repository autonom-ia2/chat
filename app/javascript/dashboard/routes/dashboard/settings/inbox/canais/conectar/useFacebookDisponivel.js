import { computed } from 'vue';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

// Dá para conectar o WhatsApp oficial pelo Facebook nesta conta? As mesmas condições do `channels/Whatsapp.vue` e do
// Adicionar canal. `foraDoAr`: a Meta suspendeu a criação de canais por aqui.
export const useFacebookDisponivel = () => {
  const {
    isCloudFeatureEnabled,
    isOnChatwootCloud,
    isMetaInboxCreationDisabled,
  } = useAccount();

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

  return { temFacebook, foraDoAr };
};
