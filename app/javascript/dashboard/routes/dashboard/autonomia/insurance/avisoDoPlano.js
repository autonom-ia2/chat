import { reportarSemDados } from 'dashboard/helper/sentryPrivacy';

// #3719 PR 4 (decisão 14) — o aviso do Agente de Cotação no sino: o último dia grátis e a pausa
// (`Autonomia::Insurance::AvisoDoPlano`). Só vai para quem administra a conta. Ao tocar, marca como lido e abre a
// Cotação, onde estão o "OK, quero continuar" e o "Voltar a atender". A lista de avisos do Chatwoot
// (inbox/InboxList.vue) só chama. O da Prospecção (#3912 PR 4, `prospecting/avisoDoPlano.js`) usa o mesmo caminho, com o
// destino dele.
export const AVISO_DO_PLANO = 'cotacao_plano';

export const abrirAvisoDoPlano = async (
  aviso,
  { store, router, meta, destino = { name: 'autonomia_insurance_agent' } }
) => {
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
    reportarSemDados(erro, {
      tela: `aviso_do_plano:${aviso.notificationType}`,
    });
  }
  router.push(destino);
};
