import { computed, getCurrentInstance } from 'vue';
import { getUserPermissions } from 'dashboard/helper/permissionsHelper';
import { INTEGRATION_MANAGE_PERMISSION } from 'dashboard/constants/permissions';

// #3532 — quem cuida da chave da OpenAI da conta (Integrações: o administrador ou a função com `integration_manage`, o
// mesmo critério do AccountUser#permission_granted?) vê o botão "Colocar crédito na OpenAI". Os outros veem o passo de
// avisar o administrador. Sem a store (linha montada sozinha), ninguém vê o botão.
export function usePodeColocarCredito() {
  const instancia = getCurrentInstance();
  return computed(() => {
    const store = instancia?.proxy?.$store;
    const usuario = store?.getters?.getCurrentUser;
    if (!usuario?.accounts) return false;
    const permissoes = getUserPermissions(
      usuario,
      store.getters.getCurrentAccountId
    );
    return (
      permissoes.includes('administrator') ||
      permissoes.includes(INTEGRATION_MANAGE_PERMISSION)
    );
  });
}
