// #3649 — a flag adicionar_canal_novo decide, na rota settings_inbox_new, entre a escolha nova do canal e a de sempre.
// Desligada: tudo como antes (o cabeçalho "Caixas de Entrada", o trilho de passos e a grade antiga).
import { computed } from 'vue';
import { useRoute } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

export const useAdicionarCanalNovo = () => {
  const route = useRoute();
  const { isCloudFeatureEnabled } = useAccount();
  return computed(
    () =>
      route.name === 'settings_inbox_new' &&
      isCloudFeatureEnabled(FEATURE_FLAGS.ADICIONAR_CANAL_NOVO)
  );
};
