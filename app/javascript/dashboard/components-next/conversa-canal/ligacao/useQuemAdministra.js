import { computed, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { nomeDeQuemAdministra } from './ligacao';

// #3530 — o nome de quem administra a conta, para a equipe saber quem resolve a chave ou o crédito da IA. A lista de
// pessoas da conta é a do painel (agents/get); se ainda não veio, é pedida uma vez. Sem nome, ou com mais de um
// administrador (o aviso vai a todos), "quem cuida da conta": "Avisar quem cuida da conta".
// Um pedido só por vez: várias linhas da mesma conversa montam juntas, antes de a lista chegar.
let pedindo = false;

export const useQuemAdministra = () => {
  const { t } = useI18n();
  const store = useStore();
  const agentes = useMapGetter('agents/getAgents');
  onMounted(() => {
    if (agentes.value?.length || pedindo) return;
    pedindo = true;
    Promise.resolve(store.dispatch('agents/get')).finally(() => {
      pedindo = false;
    });
  });
  return computed(() => {
    const admins = (agentes.value || []).filter(
      agente => agente.role === 'administrator'
    );
    return (
      (admins.length === 1 && nomeDeQuemAdministra(admins)) ||
      t('LIGACAO_NO_PAINEL.CONVERSA.QUEM_CUIDA_DA_CONTA')
    );
  });
};
