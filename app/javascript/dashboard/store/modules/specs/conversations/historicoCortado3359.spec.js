import { createStore } from 'vuex';
import conversations from '../../conversations';
import MessageApi from 'dashboard/api/inbox/message';

vi.mock('shared/helpers/mitt', () => ({
  emitter: { emit: vi.fn(), on: vi.fn(), off: vi.fn() },
}));
vi.mock('dashboard/api/inbox/message', () => ({
  default: { url: '/mensagens', getPreviousMessages: vi.fn() },
}));

import { emitter } from 'shared/helpers/mitt';

const CONVERSA = 7;
const OUTRA = 8;

const mensagem = (id, criadaEm, extra = {}) => ({
  id,
  conversation_id: CONVERSA,
  content: `mensagem ${id}`,
  message_type: 0,
  content_type: 'text',
  status: 'sent',
  created_at: criadaEm,
  conversation: { unread_count: 1 },
  ...extra,
});

const porData = (a, b) => a.created_at - b.created_at || a.id - b.id;
const antes = (a, b) => porData(a, b) < 0;

// As regras e os limites de MessageFinder e ConversaCanal::MensagensPorData.
let ordenadas = [];
const responder = (todas, { before, after, byDate }) => {
  if (ordenadas.de !== todas || ordenadas.length !== todas.length) {
    ordenadas = Object.assign([...todas].sort(porData), { de: todas });
  }
  const achar = id => ordenadas.find(item => item.id === Number(id));
  const ate = achar(before);
  const desde = achar(after);
  if (byDate && !before && !after) return ordenadas.slice(-20);
  if (byDate && ate && !after) {
    return ordenadas.filter(item => antes(item, ate)).slice(-20);
  }
  if (byDate && ate && desde && antes(desde, ate)) {
    return ordenadas
      .filter(item => !antes(item, desde) && antes(item, ate))
      .slice(0, 1000);
  }
  if (after && before) {
    return ordenadas
      .filter(item => item.id >= Number(after) && item.id < Number(before))
      .slice(0, 1000);
  }
  if (before) return ordenadas.filter(item => item.id < before).slice(-20);
  if (after) return ordenadas.filter(item => item.id > after).slice(0, 100);
  return ordenadas.slice(-20);
};

describe('histórico cortado (#3359)', () => {
  let servidor;
  let store;

  const conversa = () =>
    store.state.conversations.allConversations.find(c => c.id === CONVERSA);
  const ids = () => conversa().messages.map(({ id }) => id);
  const idsDoServidor = () => [...servidor].sort(porData).map(({ id }) => id);
  const proximoId = () => Math.max(0, ...servidor.map(({ id }) => id)) + 1;

  const gravar = (criadaEm, extra) => {
    const nova = mensagem(proximoId(), criadaEm, extra);
    servidor.push(nova);
    return nova;
  };
  // A importação grava sem avisar a tela: número novo, data antiga.
  const importar = (quantas, desde, passo = 1) => {
    let id = proximoId();
    for (let i = 0; i < quantas; i += 1) {
      servidor.push(mensagem(id, desde + i * passo));
      id += 1;
    }
  };

  const montar = mensagens => {
    store = createStore({
      modules: {
        conversations: {
          ...conversations,
          actions: {
            ...conversations.actions,
            autoTranslateMessages: () => {},
            markMessagesRead: () => {},
          },
          state: {
            ...conversations.state,
            allConversations: [
              { id: CONVERSA, messages: mensagens, meta: {} },
              { id: OUTRA, messages: [], meta: {}, dataFetched: true },
            ],
            selectedChatId: null,
            attachments: {},
            syncConversationsMessages: {},
          },
        },
        conversationMetadata: {
          namespaced: true,
          mutations: { SET_CONVERSATION_METADATA: () => {} },
        },
      },
      getters: {
        getCurrentUserID: () => 1,
        canOperateConversation: () => () => true,
      },
    });
  };

  const abrir = after =>
    store.dispatch('setActiveChat', { data: conversa(), after });
  const caiu = () =>
    store.dispatch('setConversationLastMessageId', {
      conversationId: CONVERSA,
    });
  const voltou = () =>
    store.dispatch('syncActiveConversationMessages', {
      conversationId: CONVERSA,
    });
  const aoVivo = (criadaEm, extra) =>
    store.dispatch('addMessage', gravar(criadaEm, extra));
  const rolarParaCima = () =>
    store.dispatch('fetchPreviousMessages', {
      conversationId: CONVERSA,
      before: conversa().messages[0].id,
    });
  const rolarAteOComeco = async () => {
    for (let i = 0; i < 1000 && !conversa().allMessagesLoaded; i += 1) {
      // eslint-disable-next-line no-await-in-loop
      await rolarParaCima();
    }
  };
  const descerAteOFim = async () => {
    for (let i = 0; i < 100 && conversa().lacunaApos; i += 1) {
      // eslint-disable-next-line no-await-in-loop
      await store.dispatch('carregarLacuna', CONVERSA);
    }
  };

  // Uma conversa com 60 mensagens normais, de 10 em 10 segundos, e a última na lista.
  beforeEach(async () => {
    vi.clearAllMocks();
    servidor = [];
    for (let i = 0; i < 60; i += 1) gravar(100000 + i * 10);
    MessageApi.getPreviousMessages.mockImplementation(async params => ({
      data: { meta: {}, payload: responder(servidor, params) },
    }));
    montar([servidor[59]]);
  });

  describe('aba aberta durante a importação', () => {
    it('com a conexão de pé, mostra na hora a resposta nova e traz cada importada uma vez, no lugar dela', async () => {
      await abrir();
      importar(700, 1000);
      await aoVivo(200000);

      expect(ids().at(-1)).toBe(61 + 700);
      expect(ids()).toHaveLength(22);

      await rolarAteOComeco();
      expect(ids()).toEqual(idsDoServidor());
    });

    it('com a conexão caída e milhares de importadas, a volta mostra a resposta nova em duas buscas, sem carregar a importação', async () => {
      await abrir();
      await caiu();
      importar(5000, 1000);
      const resposta = gravar(200000);
      importar(5000, 50000);
      MessageApi.getPreviousMessages.mockClear();
      await voltou();

      expect(ids().at(-1)).toBe(resposta.id);
      expect(ids()).toEqual(idsDoServidor().slice(-20));
      expect(MessageApi.getPreviousMessages).toHaveBeenCalledTimes(2);
    });

    it('depois da volta, rolar traz cada importada uma vez, no lugar dela', async () => {
      await abrir();
      await caiu();
      importar(400, 1000);
      gravar(200000);
      importar(300, 50000);
      await voltou();
      await rolarAteOComeco();

      expect(ids()).toEqual(idsDoServidor());
    });

    it('com as importadas no meio das que já estavam na tela, não esconde nem repete nenhuma', async () => {
      await abrir();
      await rolarParaCima();
      await caiu();
      importar(500, 100300, 0.5);
      gravar(200000);
      await voltou();
      await rolarAteOComeco();

      expect(ids()).toEqual(idsDoServidor());
    });

    it('a que chega ao vivo durante a releitura não se perde nem se repete', async () => {
      await abrir();
      await caiu();
      importar(150, 1000);
      gravar(200000);
      const responderDeVerdade =
        MessageApi.getPreviousMessages.getMockImplementation();
      MessageApi.getPreviousMessages.mockImplementation(async params => {
        const resposta = await responderDeVerdade(params);
        if (!params.after) aoVivo(200010);
        return resposta;
      });
      await voltou();

      expect(ids().slice(-2)).toEqual([211, 212]);
      expect(new Set(ids()).size).toBe(ids().length);
    });
  });

  describe('volta da conexão', () => {
    it.each([0, 1, 19, 20, 30, 99, 100, 101, 250])(
      'com %i mensagens novas, mostra todas, inclusive a última',
      async quantas => {
        await abrir();
        await caiu();
        for (let i = 0; i < quantas; i += 1) gravar(200000 + i);
        await voltou();
        expect(ids().at(-1)).toBe(60 + quantas);

        await rolarAteOComeco();
        expect(ids()).toEqual(idsDoServidor());
      }
    );

    it('com menos de 100 novas, quem lia o histórico não perde o que já tinha carregado', async () => {
      await abrir();
      await rolarParaCima();
      const carregadas = ids();
      await caiu();
      gravar(200000);
      await voltou();

      expect(ids()).toEqual([...carregadas, 61]);
    });

    it.each([5, 30, 150])(
      'a conversa já carregada e reaberta durante a queda mostra as %i novas e as de data antiga',
      async quantas => {
        await abrir();
        await rolarParaCima();
        // A queda acontece com outra conversa aberta: esta não ganha marca.
        store.commit('SET_CURRENT_CHAT_WINDOW', { id: OUTRA });
        for (let i = 0; i < quantas; i += 1) gravar(200000 + i);
        gravar(100405);
        await abrir();
        await voltou();
        await rolarAteOComeco();

        expect(ids()).toEqual(idsDoServidor());
      }
    );

    it('a conversa cuja abertura falhou durante a queda abre com o histórico', async () => {
      MessageApi.getPreviousMessages.mockRejectedValueOnce(new Error('rede'));
      await abrir();
      expect(conversa().dataFetched).toBeUndefined();
      await voltou();

      expect(ids()).toEqual(idsDoServidor().slice(-20));
      expect(conversa().dataFetched).toBe(true);
    });

    it('a marca de uma queda não é usada em outra', async () => {
      await abrir();
      await caiu();
      // Vai para a outra conversa, a conexão volta e a lista é relida: esta fica só com a última.
      for (let i = 0; i < 40; i += 1) gravar(200000 + i);
      store.commit('SET_CURRENT_CHAT_WINDOW', { id: OUTRA });
      store.commit('SET_ALL_CONVERSATION', [
        { id: CONVERSA, messages: [servidor.at(-1)], meta: {} },
      ]);
      // Segunda queda: abre esta, a busca falha e a conexão volta.
      gravar(300000);
      MessageApi.getPreviousMessages.mockRejectedValueOnce(new Error('rede'));
      await abrir();
      await voltou();

      expect(ids()).toEqual(idsDoServidor().slice(-20));
    });

    it('se a sincronização falhar, a queda seguinte ainda busca o que faltou na primeira', async () => {
      await abrir();
      await caiu();
      gravar(200000);
      MessageApi.getPreviousMessages.mockRejectedValueOnce(new Error('rede'));
      await voltou();
      await aoVivo(200010);
      await caiu();
      await voltou();

      expect(ids().slice(-3)).toEqual([60, 61, 62]);
    });

    it('uma página antiga que chega depois da releitura não abre buraco', async () => {
      await abrir();
      await rolarParaCima();
      await caiu();
      for (let i = 0; i < 150; i += 1) gravar(200000 + i);
      let entregar;
      MessageApi.getPreviousMessages.mockImplementationOnce(
        params =>
          new Promise(resolve => {
            entregar = () =>
              resolve({
                data: { meta: {}, payload: responder(servidor, params) },
              });
          })
      );
      const atrasada = rolarParaCima();
      await voltou();
      entregar();
      await atrasada;
      expect(ids()).toEqual(idsDoServidor().slice(-20));

      await rolarAteOComeco();
      expect(ids()).toEqual(idsDoServidor());
    });

    it('a mensagem que está sendo enviada continua na tela', async () => {
      await abrir();
      await caiu();
      for (let i = 0; i < 150; i += 1) gravar(200000 + i);
      await store.dispatch('addMessage', mensagem('uuid-1', 1));
      await voltou();

      expect(ids().slice(-2)).toEqual([210, 'uuid-1']);
    });

    it('avisa a tela para mostrar a última só quando releu a conversa', async () => {
      await abrir();
      await caiu();
      gravar(200000);
      await voltou();
      expect(emitter.emit).not.toHaveBeenCalled();

      await caiu();
      for (let i = 0; i < 150; i += 1) gravar(300000 + i);
      await voltou();
      expect(emitter.emit).toHaveBeenCalledWith('SCROLL_TO_MESSAGE', {
        conversationId: CONVERSA,
      });
    });
  });

  describe('link da busca', () => {
    it.each([5, 999, 1000, 1001, 3500])(
      'mostra a procurada, e descer até o fim chega à última, com %i depois dela',
      async quantas => {
        importar(quantas - 1, 200000);
        montar([gravar(900000)]);
        await abrir('60');

        expect(ids()[0]).toBe(60);
        expect(ids().at(-1)).toBe(servidor.at(-1).id);
        expect(ids().length).toBeLessThanOrEqual(1001);

        await descerAteOFim();
        expect(ids()).toEqual(idsDoServidor().slice(59));

        await rolarAteOComeco();
        expect(ids()).toEqual(idsDoServidor());
      }
    );

    it('com o trecho do meio por buscar, a nova entra no fim e a atualização de uma do meio não fecha o trecho', async () => {
      importar(2500, 200000);
      montar([gravar(900000)]);
      await abrir('60');
      await aoVivo(900010);
      await store.dispatch(
        'updateMessage',
        servidor.find(({ id }) => id === 2000)
      );
      expect(ids()).not.toContain(2000);
      expect(ids().at(-1)).toBe(servidor.at(-1).id);

      await descerAteOFim();
      expect(ids()).toEqual(idsDoServidor().slice(59));
    });

    it('com o trecho do meio por buscar, a volta da conexão também não o fecha', async () => {
      importar(2500, 200000);
      montar([gravar(900000)]);
      await abrir('60');
      await caiu();
      gravar(900010);
      gravar(202400.5);
      await voltou();
      expect(ids().at(-1)).toBe(servidor.at(-2).id);

      await descerAteOFim();
      expect(ids()).toEqual(idsDoServidor().slice(59));
    });

    it('reler o fim com o trecho do meio por buscar deixa só as últimas, sem trecho faltando', async () => {
      importar(2500, 200000);
      montar([gravar(900000)]);
      await abrir('60');
      const trecho = store.dispatch('carregarLacuna', CONVERSA);
      await store.dispatch('relerDoFim', CONVERSA);
      await trecho;

      expect(conversa().lacunaApos).toBeNull();
      expect(ids()).toEqual(idsDoServidor().slice(-20));
    });

    it.each([61, 62, 63])(
      'para a %i, que chegou ao vivo com a conversa fechada, abre com o histórico',
      async procurada => {
        await aoVivo(200000);
        await aoVivo(200010);
        await aoVivo(200020);
        await abrir(String(procurada));

        expect(conversa().allMessagesLoaded).toBeFalsy();
        expect(ids()).toEqual(idsDoServidor().slice(-24));

        await rolarAteOComeco();
        expect(ids()).toEqual(idsDoServidor());
      }
    );

    it('para uma importada que a tela não recebeu, entre as que estão na memória, mostra a procurada', async () => {
      const importada = gravar(150000);
      await aoVivo(200000);
      await abrir(String(importada.id));

      expect(ids()).toEqual([importada.id, 62]);
      await rolarAteOComeco();
      expect(ids()).toEqual(idsDoServidor());
    });

    it('para uma mais nova que a última da memória, com a conexão caída, mostra a procurada', async () => {
      const nova = gravar(200000);
      await abrir(String(nova.id));

      expect(ids()).toEqual(idsDoServidor().slice(-20));
    });

    it('para uma que não existe mais, abre no fim com o histórico', async () => {
      await abrir('999999');

      expect(conversa().dataFetched).toBe(true);
      expect(ids()).toEqual(idsDoServidor().slice(-20));
    });

    it('numa conversa já carregada, busca a procurada que ainda não veio', async () => {
      await abrir();
      store.commit('SET_CURRENT_CHAT_WINDOW', { id: OUTRA });
      await abrir('3');

      expect(ids()).toEqual(idsDoServidor().slice(2));
    });
  });

  it('sem queda, sem link e sem importação, as buscas são as mesmas de antes', async () => {
    await abrir();
    await rolarParaCima();
    await aoVivo(200000);

    expect(
      MessageApi.getPreviousMessages.mock.calls.map(
        ([{ before, after, byDate }]) => ({ before, after, byDate })
      )
    ).toEqual([
      { before: 60, after: undefined, byDate: true },
      { before: 40, after: undefined, byDate: true },
    ]);
    expect(ids()).toEqual(idsDoServidor().slice(-42));
  });
});
