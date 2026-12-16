// #3911 — quando o Instagram vai para a jornada nova: conectar_meta_novo ligada e sem o cadastro assistido
// (instagram_assisted_onboarding). Com o assistido, a conta entra como testadora do aplicativo, caminho que só existe na
// tela de sempre: a ida (InstagramPorta) e a volta do login (AgentesPorta) seguem a mesma regra.
import { computed } from 'vue';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { FLAG_DO_INSTAGRAM, useFlagLigada } from '../jornada';

export const useInstagramNaJornada = () => {
  const ligada = useFlagLigada();
  const { isCloudFeatureEnabled } = useAccount();
  return computed(
    () =>
      ligada(FLAG_DO_INSTAGRAM) &&
      !isCloudFeatureEnabled(FEATURE_FLAGS.INSTAGRAM_ASSISTED_ONBOARDING)
  );
};
