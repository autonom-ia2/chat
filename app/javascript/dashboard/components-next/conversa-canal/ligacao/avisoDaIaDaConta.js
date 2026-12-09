import { CRM_AI_INTEGRATION_ID } from 'dashboard/helper/crmAiKey';
import { destinoDaChave } from './ligacao';
import { reportarSemDados } from 'dashboard/helper/sentryPrivacy';

// #3508 — o aviso do sino "o resumo das ligações parou pela chave da OpenAI da conta"
// (recusada ou sem crédito). Só vai para quem administra a conta. Ao clicar, marca como lido
// e abre a página da chave com o passo a passo e o campo à vista (?chave=trocar). Sem crédito, a chave
// está certa: abre a cobrança da OpenAI, como o cartão e a faixa (trocar a chave não resolveria). A lista de avisos do Chatwoot (inbox/InboxList.vue) só chama.
export const AVISO_DA_IA_DA_CONTA = 'ia_da_conta';

const marcarComoLido = async (aviso, store, meta) => {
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
};

export const abrirAvisoDaIaDaConta = async (aviso, { store, router, meta }) => {
  // A cobrança da OpenAI abre antes de qualquer await: o Safari do iPhone só deixa abrir
  // janela nova no mesmo passo do toque, e depois de um await o toque no sino não fazia nada.
  const { link } = destinoDaChave(aviso.meta?.estado);
  if (link) window.open(link, '_blank', 'noopener');
  await marcarComoLido(aviso, store, meta);
  if (link) return;
  router.push({
    name: 'settings_applications_integration',
    params: { integration_id: CRM_AI_INTEGRATION_ID },
    query: {
      chave: 'trocar',
      ...(aviso.meta?.estado ? { motivo: aviso.meta.estado } : {}),
    },
  });
};
