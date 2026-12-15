import { abrirAvisoDoSiteNoAr } from '../avisoDoSiteNoAr';

// #3931 — o aviso "O chat está no ar em {site}" no sino: marca só ele como lido e abre o canal em Quem atende.
const aviso = {
  id: 81,
  primaryActorId: 5,
  primaryActorType: 'Channel::WebWidget',
  primaryActor: { id: 5, inboxId: 3 },
};
const CANAL = {
  name: 'settings_inbox_show',
  params: { accountId: '1', inboxId: 3, tab: 'collaborators' },
};

const abrir = async (dispatch, item = aviso) => {
  const push = vi.fn();
  await abrirAvisoDoSiteNoAr(item, {
    store: { dispatch },
    router: { push },
    route: { params: { accountId: '1' } },
    meta: { value: { unreadCount: 2 } },
  });
  return push;
};

describe('o aviso do chat no ar', () => {
  it('marca como lido e abre o canal', async () => {
    const dispatch = vi.fn().mockResolvedValue();
    const push = await abrir(dispatch);

    expect(dispatch).toHaveBeenCalledWith('notifications/read', {
      id: 81,
      primaryActorId: 5,
      primaryActorType: 'Channel::WebWidget',
      unreadCount: 2,
    });
    expect(dispatch).toHaveBeenCalledWith('notifications/unReadCount');
    expect(push).toHaveBeenCalledWith(CANAL);
  });

  it('não deu para marcar como lido: o canal abre mesmo assim', async () => {
    const push = await abrir(vi.fn().mockRejectedValue(new Error('rede')));

    expect(push).toHaveBeenCalledWith(CANAL);
  });

  it('o canal está sendo apagado: abre a lista de canais', async () => {
    const push = await abrir(vi.fn().mockResolvedValue(), {
      ...aviso,
      primaryActor: { id: 5, inboxId: null },
    });

    expect(push).toHaveBeenCalledWith({
      name: 'settings_inbox_list',
      params: { accountId: '1' },
    });
  });
});
