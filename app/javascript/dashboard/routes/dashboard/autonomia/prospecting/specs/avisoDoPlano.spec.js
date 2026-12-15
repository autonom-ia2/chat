import { abrirAvisoDoPlano } from 'dashboard/routes/dashboard/autonomia/insurance/avisoDoPlano';
import {
  AVISO_DO_PLANO_DA_PROSPECCAO,
  destinoDoAvisoDaProspeccao,
} from '../avisoDoPlano';

// #3912 PR 4 — o aviso da Prospecção no sino: marca como lido e abre o começo da Prospecção, com a faixa do plano.
const loja = novaOn => ({
  dispatch: vi.fn().mockResolvedValue(),
  getters: {
    getCurrentAccountId: 1,
    'accounts/isFeatureEnabledonAccount': () => novaOn,
  },
});

describe('aviso da Prospecção no sino', () => {
  it('abre a porta da Prospecção nova, ou a busca de sempre sem ela', () => {
    expect(destinoDoAvisoDaProspeccao(loja(true))).toEqual({
      name: 'autonomia_prospecting_achar',
    });
    expect(destinoDoAvisoDaProspeccao(loja(false))).toEqual({
      name: 'autonomia_prospecting_search',
    });
  });

  const aviso = {
    id: 7,
    notificationType: AVISO_DO_PLANO_DA_PROSPECCAO,
    primaryActorId: 3,
    primaryActorType: 'Autonomia::PlanoDeAgente',
  };
  const abrir = (store, router) =>
    abrirAvisoDoPlano(aviso, {
      store,
      router,
      meta: { value: { unreadCount: 2 } },
      destino: destinoDoAvisoDaProspeccao(store),
    });

  it('marca aquele aviso como lido e vai à Prospecção', async () => {
    const store = loja(true);
    const router = { push: vi.fn() };

    await abrir(store, router);

    expect(store.dispatch).toHaveBeenCalledWith('notifications/read', {
      id: 7,
      primaryActorId: 3,
      primaryActorType: 'Autonomia::PlanoDeAgente',
      unreadCount: 2,
    });
    expect(store.dispatch).toHaveBeenCalledWith('notifications/unReadCount');
    expect(router.push).toHaveBeenCalledWith({
      name: 'autonomia_prospecting_achar',
    });
  });

  it('se marcar como lido falhar, a Prospecção abre mesmo assim', async () => {
    const store = loja(true);
    store.dispatch.mockRejectedValueOnce(new Error('rede'));
    const router = { push: vi.fn() };

    await abrir(store, router);

    expect(store.dispatch).not.toHaveBeenCalledWith(
      'notifications/unReadCount'
    );
    expect(router.push).toHaveBeenCalledWith({
      name: 'autonomia_prospecting_achar',
    });
  });
});
