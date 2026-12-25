import wahaInboxAPI from '../wahaInbox';
import ApiClient from '../ApiClient';

describe('#WahaInboxAPI', () => {
  it('creates correct instance', () => {
    expect(wahaInboxAPI).toBeInstanceOf(ApiClient);
    expect(wahaInboxAPI).toHaveProperty('connection');
    expect(wahaInboxAPI).toHaveProperty('status');
    expect(wahaInboxAPI).toHaveProperty('reconnect');
  });

  describe('API calls', () => {
    const originalAxios = window.axios;
    const axiosMock = {
      post: vi.fn(() => Promise.resolve()),
      get: vi.fn(() => Promise.resolve()),
    };

    beforeEach(() => {
      window.axios = axiosMock;
    });

    afterEach(() => {
      window.axios = originalAxios;
    });

    // #1941: só o estado da conexão, sem QR, para a faixa da lista da caixa.
    it('#status', () => {
      wahaInboxAPI.status(7);
      expect(axiosMock.get).toHaveBeenCalledWith(
        `${wahaInboxAPI.url}/7/status`
      );
    });

    it('#connection', () => {
      wahaInboxAPI.connection(7);
      expect(axiosMock.get).toHaveBeenCalledWith(
        `${wahaInboxAPI.url}/7/connection`
      );
    });

    // #3419: outro número na caixa bloqueada, e a desistência antes de ler o QR Code.
    it('#reconnect manda só o que foi pedido', () => {
      const url = `${wahaInboxAPI.url}/7/reconnect`;
      wahaInboxAPI.reconnect(7);
      wahaInboxAPI.reconnect(7, { otherNumber: true });
      wahaInboxAPI.reconnect(7, { cancelOtherNumber: true });
      wahaInboxAPI.reconnect(7, { onlyIfOut: true });
      wahaInboxAPI.reconnect(7, { sameNumber: true });
      wahaInboxAPI.reconnect(7, { onlyIfOut: true, startOver: true });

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
      expect(axiosMock.post).toHaveBeenNthCalledWith(6, url, {
        only_if_out: true,
        start_over: true,
      });
    });

    // #3326: trazer as conversas do período desconectado.
    it('#trazida, #trazer e #continuar', () => {
      const pedido = { periodo: '7', dia: '', grupos: false };
      wahaInboxAPI.trazida(7);
      wahaInboxAPI.trazer(7, pedido);
      wahaInboxAPI.continuar(7);

      const url = `${wahaInboxAPI.url}/7/trazida`;
      expect(axiosMock.get).toHaveBeenCalledWith(url);
      expect(axiosMock.post).toHaveBeenNthCalledWith(1, url, pedido);
      expect(axiosMock.post).toHaveBeenNthCalledWith(2, `${url}/continuar`);
    });
  });
});
