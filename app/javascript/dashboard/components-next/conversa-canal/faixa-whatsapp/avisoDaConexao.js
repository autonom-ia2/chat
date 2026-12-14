import { reportarSemDados } from 'dashboard/helper/sentryPrivacy';

// #3326 — o aviso do sino "o WhatsApp da caixa desconectou". Ao clicar, marca como lido e abre as conversas da caixa, onde a
// faixa diz como reconectar. A lista de avisos do Chatwoot (inbox/InboxList.vue) só chama.
export const AVISO_DA_CONEXAO = 'whatsapp_conexao';

export const abrirAvisoDaConexao = async (
  aviso,
  { store, router, route, meta }
) => {
  const { id, primaryActorId, primaryActorType, primaryActor } = aviso;
  try {
    await store.dispatch('notifications/read', {
      id,
      primaryActorId,
      primaryActorType,
      unreadCount: meta.value.unreadCount,
    });
    store.dispatch('notifications/unReadCount');
  } catch (erro) {
    // A caixa abre mesmo assim; marcar como lido fica para a próxima.
    reportarSemDados(erro, { tela: 'aviso_da_conexao_do_whatsapp' });
  }
  router.push({
    name: 'inbox_dashboard',
    params: {
      accountId: route.params.accountId,
      inbox_id: primaryActor.inboxId,
    },
  });
};
