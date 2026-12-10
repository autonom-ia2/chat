// #3649 — a flag adicionar_canal_novo decide, na rota settings_inbox_new, entre a escolha nova do canal e a de sempre.
// Desligada: tudo como antes (o cabeçalho "Caixas de Entrada", o trilho de passos e a grade antiga).
// Lê a conta pelo número da rota (como o `inbox.routes.js`): no F5, antes de a conta chegar, dá falso em vez de quebrar.
import { computed } from 'vue';
import { useRoute } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

export const useAdicionarCanalNovo = () => {
  const route = useRoute();
  const ligadaNaConta = useMapGetter('accounts/isFeatureEnabledonAccount');
  return computed(
    () =>
      route.name === 'settings_inbox_new' &&
      !!ligadaNaConta.value(
        Number(route.params.accountId),
        FEATURE_FLAGS.ADICIONAR_CANAL_NOVO
      )
  );
};
