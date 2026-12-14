import { createStore } from 'vuex';
import conversasFixadas from '../conversasFixadas';

// #3363 — o que a pessoa fixou, lido do servidor e trocado aqui.
const promessa = () => {
  const controle = {};
  controle.espera = new Promise((resolve, reject) => {
    Object.assign(controle, { resolve, reject });
  });
  return controle;
};
const resposta = ids => ({ data: { payload: ids } });

describe('conversasFixadas', () => {
  let store;
  let axiosAntes;
  const ids = () => store.getters['conversasFixadas/getIds'];

  beforeEach(() => {
    axiosAntes = window.axios;
    window.axios = { get: vi.fn(), post: vi.fn(), delete: vi.fn() };
    store = createStore({
      modules: {
        conversasFixadas: { ...conversasFixadas, state: () => ({ ids: null }) },
      },
    });
  });
  afterEach(() => {
    window.axios = axiosAntes;
  });

  it('lê, fixa sem repetir e desafixa', async () => {
    window.axios.get.mockResolvedValue(resposta([7, 9]));
    await store.dispatch('conversasFixadas/ler');
    expect(window.axios.get).toHaveBeenCalledWith('/api/v1/conversas_fixadas');
    expect(ids()).toEqual([7, 9]);

    await store.dispatch('conversasFixadas/fixar', 9);
    await store.dispatch('conversasFixadas/fixar', 3);
    expect(window.axios.post).toHaveBeenLastCalledWith(
      '/api/v1/conversations/3/fixar'
    );
    expect(ids()).toEqual([7, 9, 3]);

    await store.dispatch('conversasFixadas/desafixar', 7);
    expect(window.axios.delete).toHaveBeenCalledWith(
      '/api/v1/conversations/7/fixar'
    );
    expect(ids()).toEqual([9, 3]);
  });

  it('se o servidor recusa, nada muda e o erro chega à tela', async () => {
    store.commit('conversasFixadas/SET_CONVERSAS_FIXADAS', [7]);
    window.axios.post.mockRejectedValue(new Error('500'));
    window.axios.delete.mockRejectedValue(new Error('500'));

    await expect(store.dispatch('conversasFixadas/fixar', 3)).rejects.toThrow();
    await expect(
      store.dispatch('conversasFixadas/desafixar', 7)
    ).rejects.toThrow();
    expect(ids()).toEqual([7]);
  });

  it('se a leitura falha, fica o que havia', async () => {
    store.commit('conversasFixadas/SET_CONVERSAS_FIXADAS', [7]);
    window.axios.get.mockRejectedValue(new Error('sem rede'));

    await store.dispatch('conversasFixadas/ler');

    expect(ids()).toEqual([7]);
  });

  it('de duas leituras, vale a última pedida', async () => {
    const velha = promessa();
    window.axios.get.mockReturnValueOnce(velha.espera);
    const primeira = store.dispatch('conversasFixadas/ler');
    window.axios.get.mockResolvedValueOnce(resposta([1, 2]));
    await store.dispatch('conversasFixadas/ler');
    velha.resolve(resposta([1]));
    await primeira;

    expect(ids()).toEqual([1, 2]);
  });

  it('fixar no meio de uma leitura não se perde: lê de novo', async () => {
    const antes = promessa();
    window.axios.get
      .mockReturnValueOnce(antes.espera)
      .mockResolvedValueOnce(resposta([7, 3]));
    const leitura = store.dispatch('conversasFixadas/ler');
    await store.dispatch('conversasFixadas/fixar', 3);
    antes.resolve(resposta([7]));
    await leitura;

    expect(ids()).toEqual([7, 3]);
  });
});
