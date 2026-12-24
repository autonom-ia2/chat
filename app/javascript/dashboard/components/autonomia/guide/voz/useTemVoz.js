import { computed } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';

// A conversa por voz com o Guia está ligada nesta conta (#4086)? O servidor confere de novo.
export const useTemVoz = () => {
  const accountId = useMapGetter('getCurrentAccountId');
  const temRecurso = useMapGetter('accounts/isFeatureEnabledonAccount');
  return computed(() => temRecurso.value(accountId.value, 'guia_por_voz'));
};
