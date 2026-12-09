import { CRM_AI_INTEGRATION_ID } from 'dashboard/helper/crmAiKey';
import { reportarSemDados } from 'dashboard/helper/sentryPrivacy';

// #3508 — o aviso do sino "o resumo das ligações parou pela chave da OpenAI da conta"
// (recusada ou sem crédito). Só vai para quem administra a conta. Ao clicar, marca como lido
// e abre a página da chave com o passo a passo e o campo à vista (?chave=trocar), onde também
// está o link da cobrança da OpenAI. A lista de avisos do Chatwoot (inbox/InboxList.vue) só chama.
export const AVISO_DA_IA_DA_CONTA = 'ia_da_conta';

export const abrirAvisoDaIaDaConta = async (aviso, { store, router, meta }) => {
  const { id, primaryActorId, primaryActorType } = aviso;
  try {
    await store.dispatch('notifications/read', {
      id,
      primaryActorId,
      primaryActorType,
      unreadCount: meta.value.unreadCount,
    });
    store.dispatch('notifications/unReadCount');
  } catch (erro) {
    // A página abre mesmo assim; marcar como lido fica para a próxima.
    reportarSemDados(erro, { tela: 'aviso_da_ia_da_conta' });
  }
  router.push({
    name: 'settings_applications_integration',
    params: { integration_id: CRM_AI_INTEGRATION_ID },
    query: { chave: 'trocar' },
  });
};
