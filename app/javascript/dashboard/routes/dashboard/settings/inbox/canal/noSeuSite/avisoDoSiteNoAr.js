import { reportarSemDados } from 'dashboard/helper/sentryPrivacy';

// #3931 — o aviso do sino "O chat está no ar em {site}" (`Widget::AvisoDeChatNoAr`). Só vai para quem mexe nos canais. Ao
// tocar, marca como lido e abre o canal em Quem atende, que é o que o texto pede para conferir. `collaborators` é o nome
// que a tela nova e a de sempre entendem. A lista de avisos do Chatwoot (inbox/InboxList.vue) só chama.
export const AVISO_DO_SITE_NO_AR = 'site_no_ar';
// #4010 — "Ninguém está respondendo o seu Direct" abre o mesmo lugar: Quem atende.
export const AVISO_DO_DIRECT_PARADO = 'direct_parado';

export const abrirAvisoDoSiteNoAr = async (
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
    // O canal abre mesmo assim; marcar como lido fica para a próxima.
    reportarSemDados(erro, { tela: 'aviso_do_site_no_ar' });
  }
  const { accountId } = route.params;
  const inboxId = primaryActor?.inboxId;
  // O canal está sendo apagado e já não tem caixa: a lista de canais é o que resta para abrir.
  router.push(
    inboxId
      ? {
          name: 'settings_inbox_show',
          params: { accountId, inboxId, tab: 'collaborators' },
        }
      : { name: 'settings_inbox_list', params: { accountId } }
  );
};
