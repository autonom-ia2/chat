import types from '../../../mutation-types';
import { mutations } from '../../conversationStats';

describe('#mutations', () => {
  describe('#SET_CONV_TAB_META', () => {
    it('set conversation stats correctly', () => {
      const state = {};
      mutations[types.SET_CONV_TAB_META](state, {
        mine_count: 1,
        unassigned_count: 1,
        all_count: 2,
      });
      expect(state).toEqual({
        mineCount: 1,
        unAssignedCount: 1,
        allCount: 2,
        atual: true,
        updatedOn: expect.any(Date),
      });
    });
  });

  // #3901: contagem que falhou fica null (a aba mostra "—"), e troca de visão marca as contagens como velhas.
  describe('#CONTAGEM_FALHOU e #CONTAGEM_DESATUALIZADA', () => {
    it('falhou: null em todas; nova visão: atual false até a resposta', () => {
      const state = {
        mineCount: 3,
        unAssignedCount: 1,
        allCount: 9,
        atual: true,
      };
      mutations.CONTAGEM_DESATUALIZADA(state);
      expect(state).toMatchObject({ allCount: 9, atual: false });
      mutations.CONTAGEM_FALHOU(state);
      expect(state).toMatchObject({
        mineCount: null,
        unAssignedCount: null,
        allCount: null,
        atual: false,
      });
    });

    it('só a lista que falhou acende "não carregou"; o próximo pedido apaga', () => {
      const state = { allCount: 9, atual: true, listaFalhou: false };
      mutations.CONTAGEM_FALHOU(state);
      expect(state.listaFalhou).toBe(false);
      mutations.LISTA_FALHOU(state);
      expect(state).toMatchObject({ allCount: null, listaFalhou: true });
      mutations.LISTA_PEDIDA(state);
      expect(state.listaFalhou).toBe(false);
    });
  });
});
