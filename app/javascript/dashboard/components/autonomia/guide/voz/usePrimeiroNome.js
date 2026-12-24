import { computed } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';

// Como o Guia chama a pessoa (#4086).
export const usePrimeiroNome = () => {
  const pessoa = useMapGetter('getCurrentUser');
  return computed(
    () =>
      (pessoa.value?.available_name || pessoa.value?.name || '')
        .trim()
        .split(' ')[0]
  );
};
