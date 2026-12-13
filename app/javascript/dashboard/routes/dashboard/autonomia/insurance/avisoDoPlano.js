import { reportarSemDados } from 'dashboard/helper/sentryPrivacy';

// #3719 PR 4 (decisão 14) — o aviso do Agente de Cotação no sino: o último dia grátis e a pausa
// (`Autonomia::Insurance::AvisoDoPlano`). Só vai para quem administra a conta. Ao tocar, marca como lido e abre a
// Cotação, onde estão o "OK, quero continuar" e o "Voltar a atender". A lista de avisos do Chatwoot
// (inbox/InboxList.vue) só chama.
export const AVISO_DO_PLANO = 'cotacao_plano';

export const abrirAvisoDoPlano = async (aviso, { store, router, meta }) => {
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
    // A Cotação abre mesmo assim; marcar como lido fica para a próxima.
    reportarSemDados(erro, { tela: 'aviso_do_plano_da_cotacao' });
  }
  router.push({ name: 'autonomia_insurance_agent' });
};
