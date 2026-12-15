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

  it('marca como lido e vai ao destino; se marcar falhar, abre mesmo assim', async () => {
    const store = loja(true);
    store.dispatch.mockRejectedValueOnce(new Error('rede'));
    const router = { push: vi.fn() };
    const aviso = {
      id: 7,
      notificationType: AVISO_DO_PLANO_DA_PROSPECCAO,
      primaryActorId: 3,
      primaryActorType: 'Autonomia::PlanoDeAgente',
    };

    await abrirAvisoDoPlano(aviso, {
      store,
      router,
      meta: { value: { unreadCount: 2 } },
      destino: destinoDoAvisoDaProspeccao(store),
    });

    expect(router.push).toHaveBeenCalledWith({
      name: 'autonomia_prospecting_achar',
    });
  });
});
