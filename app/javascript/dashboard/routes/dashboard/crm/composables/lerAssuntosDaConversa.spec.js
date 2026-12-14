import CrmKanbanAPI from 'dashboard/api/crmKanban';
import { lerAssuntosDaConversa } from './lerAssuntosDaConversa';
import { onCrmSubjectsChangedRemotely } from './useCrmConversationStages';

describe('#3401 lerAssuntosDaConversa', () => {
  let respostas;

  beforeEach(() => {
    respostas = [];
    vi.spyOn(CrmKanbanAPI, 'getConversationSubjects').mockImplementation(
      () =>
        new Promise((resolve, reject) => {
          respostas.push({ resolve, reject });
        })
    );
  });

  afterEach(() => vi.restoreAllMocks());

  it('faz um pedido só para quem pede a mesma conversa ao mesmo tempo', async () => {
    const pedidos = [lerAssuntosDaConversa(1), lerAssuntosDaConversa(1)];
    expect(CrmKanbanAPI.getConversationSubjects).toHaveBeenCalledTimes(1);

    respostas[0].resolve({ data: { payload: ['a'] } });
    expect(await Promise.all(pedidos)).toEqual([
      { data: { payload: ['a'] } },
      { data: { payload: ['a'] } },
    ]);
  });

  it('não mistura conversas', () => {
    lerAssuntosDaConversa(1);
    lerAssuntosDaConversa(2);
    expect(CrmKanbanAPI.getConversationSubjects.mock.calls).toEqual([[1], [2]]);
  });

  it('lê de novo depois que a resposta chegou, com sucesso ou com erro', async () => {
    const primeiro = lerAssuntosDaConversa(3);
    respostas[0].resolve({ data: {} });
    await primeiro;

    const segundo = lerAssuntosDaConversa(3);
    respostas[1].reject(new Error('rede'));
    await expect(segundo).rejects.toThrow('rede');

    lerAssuntosDaConversa(3);
    expect(CrmKanbanAPI.getConversationSubjects).toHaveBeenCalledTimes(3);
  });

  it('depois que os assuntos mudam, não aproveita o pedido que já estava a caminho', () => {
    lerAssuntosDaConversa(4);
    onCrmSubjectsChangedRemotely(4);
    lerAssuntosDaConversa(4);
    lerAssuntosDaConversa(4);
    expect(CrmKanbanAPI.getConversationSubjects).toHaveBeenCalledTimes(2);
  });
});
