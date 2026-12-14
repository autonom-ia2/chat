// #3419 — o reconnect de quem recebeu a caixa por convite manda só o que foi pedido, como o de quem gerencia.
import inviteConnectionAPI from '../autonomia/inviteConnection';

describe('#AutonomiaInviteConnectionAPI', () => {
  const originalAxios = window.axios;
  const axiosMock = { post: vi.fn(() => Promise.resolve()) };

  beforeEach(() => {
    window.axios = axiosMock;
  });

  afterEach(() => {
    window.axios = originalAxios;
  });

  it('#reconnect', () => {
    const url = `${inviteConnectionAPI.url}/7/reconnect`;
    inviteConnectionAPI.reconnect(7);
    inviteConnectionAPI.reconnect(7, { otherNumber: true });
    inviteConnectionAPI.reconnect(7, { cancelOtherNumber: true });
    inviteConnectionAPI.reconnect(7, { onlyIfOut: true });
    inviteConnectionAPI.reconnect(7, { sameNumber: true });

    expect(axiosMock.post).toHaveBeenNthCalledWith(1, url, undefined);
    expect(axiosMock.post).toHaveBeenNthCalledWith(2, url, {
      other_number: true,
    });
    expect(axiosMock.post).toHaveBeenNthCalledWith(3, url, {
      cancel_other_number: true,
    });
    expect(axiosMock.post).toHaveBeenNthCalledWith(4, url, {
      only_if_out: true,
    });
    expect(axiosMock.post).toHaveBeenNthCalledWith(5, url, {
      same_number: true,
    });
  });
});
