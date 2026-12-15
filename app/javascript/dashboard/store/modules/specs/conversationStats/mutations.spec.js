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

    // #3943: só "Quem espera" traz o número.
    it('guarda quantos grupos há, e a resposta sem o número não apaga', () => {
      const state = {};
      const grupos = { me: 0, unassigned: 3, all: 4 };
      mutations[types.SET_CONV_TAB_META](state, { grupos });
      mutations[types.SET_CONV_TAB_META](state, { all_count: 6 });
      expect(state).toMatchObject({ allCount: 6, grupos });
    });
  });

  // #3901: contagem que falhou ou de outra visão fica com atual false (a aba nova mostra "—"); o número fica
  // guardado para a lista antiga, que continua como antes.
  describe('#CONTAGEM_FALHOU e #CONTAGEM_DESATUALIZADA', () => {
    it('falhou ou nova visão: atual false até a resposta, número guardado', () => {
      const state = {
        mineCount: 3,
        unAssignedCount: 1,
        allCount: 9,
        atual: true,
      };
      mutations.CONTAGEM_DESATUALIZADA(state);
      expect(state).toMatchObject({ allCount: 9, atual: false });
      state.atual = true;
      mutations.CONTAGEM_FALHOU(state);
      expect(state).toMatchObject({ mineCount: 3, allCount: 9, atual: false });
    });

    it('só a lista que falhou acende "não carregou"; o próximo pedido apaga', () => {
      const state = { allCount: 9, atual: true, listaFalhou: false };
      mutations.CONTAGEM_FALHOU(state);
      expect(state.listaFalhou).toBe(false);
      mutations.LISTA_FALHOU(state);
      expect(state.listaFalhou).toBe(true);
      mutations.LISTA_PEDIDA(state);
      expect(state.listaFalhou).toBe(false);
    });
  });
});
