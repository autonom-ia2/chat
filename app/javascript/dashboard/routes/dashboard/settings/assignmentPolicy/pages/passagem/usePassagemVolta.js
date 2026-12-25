import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { useHasCustomRolePermission } from 'dashboard/composables/useCanManage';
import { useMapGetter } from 'dashboard/composables/store';

// #1385 — para onde a passagem volta. A seta, o X e o "Fechar" de cada tela vão para o mesmo lugar: de onde a pessoa
// veio. Quem abriu um funil pelo Kanban (menu Configurar, `?from=crm`) volta ao Kanban, no mesmo funil
// (`?pipeline_id=`); quem veio da lista volta à lista. A lista volta a "Atribuição de agentes", onde o administrador
// e a função com assignment_manage (#1797) a encontram no menu; quem não chega lá (outra função, ou conta sem
// Atribuição) volta ao Kanban.
export const ORIGEM_KANBAN = 'crm';
// #4255 — quem veio da conferência de um canal ("Canais de cada funil") volta a ela, com o que já tinha marcado.
export const ORIGEM_CAIXA = 'caixa';

const kanban = pipelineId => ({
  name: 'crm_kanban_index',
  ...(pipelineId ? { query: { pipeline_id: String(pipelineId) } } : {}),
});

export function usePassagemVolta() {
  const route = useRoute();
  const { t } = useI18n();
  const { isAdmin } = useAdmin();
  const cuidaDaAtribuicao = useHasCustomRolePermission('assignment_manage');
  const temRecurso = useMapGetter('accounts/isFeatureEnabledonAccount');

  const daCaixa =
    route.query.from === ORIGEM_CAIXA && Boolean(route.query.caixa);

  // A volta da tela de um funil.
  const doFunil = computed(() => {
    if (daCaixa) {
      return {
        rotulo: t('CRM_KANBAN.PASSAGEM.HEROI.VOLTAR_CAIXA'),
        destino: {
          name: 'crm_caixa',
          params: { inboxId: route.query.caixa },
          query: { etapa: 4, volta: 1 },
        },
      };
    }
    if (route.query.from === ORIGEM_KANBAN) {
      return {
        rotulo: t('CRM_KANBAN.PASSAGEM.HEROI.VOLTAR_KANBAN'),
        destino: kanban(route.params.pipelineId),
      };
    }
    return {
      rotulo: t('CRM_KANBAN.PASSAGEM.HEROI.TODOS_OS_FUNIS'),
      destino: { name: 'crm_handoff_settings_index' },
    };
  });

  // A volta da lista de funis.
  const daLista = computed(() => {
    const contaId = Number(route.params.accountId);
    const chegaNaAtribuicao = isAdmin.value || cuidaDaAtribuicao.value;
    if (chegaNaAtribuicao && temRecurso.value(contaId, 'assignment_v2')) {
      return {
        rotulo: t('ASSIGNMENT_POLICY.INDEX.HEADER.TITLE'),
        destino: { name: 'assignment_policy_index' },
      };
    }
    return {
      rotulo: t('CRM_KANBAN.PASSAGEM.HEROI.VOLTAR_KANBAN'),
      destino: kanban(),
    };
  });

  return { doFunil, daLista, daCaixa };
}
