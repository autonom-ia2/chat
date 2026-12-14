import { computed, getCurrentInstance } from 'vue';
import { fusoDaConta } from 'dashboard/helper/fusoDaConta';

// #3532 — o fuso da conta para as linhas de material, que também aparecem montadas sozinhas (sem a store): ali a hora sai
// sem fuso, no padrão do Intl.
export function useFusoDaConta() {
  const store = getCurrentInstance()?.proxy?.$store;
  return computed(() => {
    if (!store) return undefined;
    const conta = store.getters['accounts/getAccount'];
    return fusoDaConta(
      typeof conta === 'function'
        ? conta(store.getters.getCurrentAccountId)
        : null
    );
  });
}
