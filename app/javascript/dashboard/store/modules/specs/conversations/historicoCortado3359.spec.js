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

const gravarDados = vi.fn();
const traduzir = vi.fn();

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
            autoTranslateMessages: (_, id) => traduzir(id),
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
          },
        },
        conversationMetadata: {
          namespaced: true,
          mutations: {
            SET_CONVERSATION_METADATA: (_, dados) => gravarDados(dados),
          },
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
  // Durante a queda, o que é gravado no servidor não chega à tela.
  const voltou = () =>
    store.dispatch('syncActiveConversationMessages', {
      conversationId: CONVERSA,
    });
  const releuDoFim = () =>
    emitter.emit.mock.calls.some(([, aviso]) => aviso?.releuDoFim);
  const aoVivo = (criadaEm, extra) =>
    store.dispatch('addMessage', gravar(criadaEm, extra));
  const rolarParaCima = () =>
    store.dispatch('fetchPreviousMessages', {
      conversationId: CONVERSA,
      before: conversa().messages.find(({ id }) => Number.isInteger(id)).id,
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
      data: { meta: { contato: 1 }, payload: responder(servidor, params) },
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
      const carregadas = ids();
      importar(5000, 1000);
      const resposta = gravar(200000);
      importar(5000, 50000);
      MessageApi.getPreviousMessages.mockClear();
      await voltou();

      expect(ids()).toEqual([...carregadas, resposta.id]);
      expect(MessageApi.getPreviousMessages).toHaveBeenCalledTimes(2);
    });

    it('depois da volta, rolar traz cada importada uma vez, no lugar dela', async () => {
      await abrir();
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
      importar(500, 100300, 0.5);
      gravar(200000);
      await voltou();
      await rolarAteOComeco();

      expect(ids()).toEqual(idsDoServidor());
    });

    it('a que chega ao vivo durante a conferência não se perde nem se repete', async () => {
      await abrir();
      importar(150, 1000);
      gravar(200000);
      const responderDeVerdade =
        MessageApi.getPreviousMessages.getMockImplementation();
      MessageApi.getPreviousMessages.mockImplementation(async params => {
        const resposta = await responderDeVerdade(params);
        aoVivo(200010 + proximoId());
        return resposta;
      });
      await voltou();

      expect(ids().slice(-3)).toEqual([211, 212, 213]);
      expect(new Set(ids()).size).toBe(ids().length);
    });

    it('com a importação pronta e nada novo, cada oscilação deixa quem lê o histórico onde estava', async () => {
      await abrir();
      importar(300, 1000);
      await rolarParaCima();
      await rolarParaCima();
      const carregadas = ids();
      for (let i = 0; i < 4; i += 1) {
        // eslint-disable-next-line no-await-in-loop
        await voltou();
        expect(ids()).toEqual(carregadas);
      }
      expect(releuDoFim()).toBe(false);
    });
  });

  describe('volta da conexão', () => {
    it.each([0, 1, 19, 20, 30, 99, 100, 101, 250, 900])(
      'com %i mensagens novas, mostra todas sem tirar do lugar quem lia o histórico',
      async quantas => {
        await abrir();
        await rolarParaCima();
        for (let i = 0; i < quantas; i += 1) gravar(200000 + i);
        await voltou();

        expect(ids()).toEqual(idsDoServidor().slice(19));
        expect(releuDoFim()).toBe(false);
        await rolarAteOComeco();
        expect(ids()).toEqual(idsDoServidor());
      }
    );

    it('com mais de 1000 novas, relê do fim e leva a tela até lá', async () => {
      await abrir();
      await rolarParaCima();
      for (let i = 0; i < 1200; i += 1) gravar(200000 + i);
      await voltou();

      expect(ids()).toEqual(idsDoServidor().slice(-20));
      expect(emitter.emit).toHaveBeenCalledWith('SCROLL_TO_MESSAGE', {
        conversationId: CONVERSA,
        voltaDaConexao: true,
        releuDoFim: true,
      });
    });

    it('com mais de 100 carregadas, confere só as 100 últimas e continua mostrando todas', async () => {
      importar(900, 1000);
      await abrir();
      await rolarAteOComeco();
      const carregadas = ids();
      for (let i = 0; i < 300; i += 1) gravar(200000 + i);
      MessageApi.getPreviousMessages.mockClear();
      await voltou();

      expect(ids()).toEqual(idsDoServidor());
      expect(MessageApi.getPreviousMessages).toHaveBeenCalledTimes(2);
      expect(MessageApi.getPreviousMessages.mock.calls[1][0].after).toBe(
        carregadas.at(-100)
      );
    });

    it.each([5, 30, 150])(
      'a conversa já carregada e reaberta durante a queda mostra as %i novas e as de data antiga',
      async quantas => {
        await abrir();
        await rolarParaCima();
        store.commit('SET_CURRENT_CHAT_WINDOW', { id: OUTRA });
        for (let i = 0; i < quantas; i += 1) gravar(200000 + i);
        gravar(100405);
        await abrir();
        await voltou();
        expect(ids()).toEqual(idsDoServidor().slice(19));

        await rolarAteOComeco();
        expect(ids()).toEqual(idsDoServidor());
      }
    );

    it('a gravada com data antiga fica para a rolagem, que não pula as do meio (#3352)', async () => {
      await abrir();
      const antiga = gravar(100005);
      const noMeio = gravar(100555);
      await voltou();
      expect(ids()).not.toContain(antiga.id);
      expect(ids()).toContain(noMeio.id);

      await rolarAteOComeco();
      expect(ids()).toEqual(idsDoServidor());
    });

    it('com a conversa toda carregada, a gravada com data antiga também aparece (#3352)', async () => {
      await abrir();
      await rolarAteOComeco();
      gravar(1);
      await voltou();
      await rolarAteOComeco();

      expect(ids()).toEqual(idsDoServidor());
    });

    it.each([0, 5, 30])(
      'a conversa cuja abertura falhou abre com o histórico na volta, com %i novas',
      async quantas => {
        MessageApi.getPreviousMessages.mockRejectedValueOnce(new Error('rede'));
        await abrir();
        expect(conversa().dataFetched).toBeUndefined();
        for (let i = 0; i < quantas; i += 1) gravar(200000 + i);
        await voltou();

        expect(ids()).toEqual(idsDoServidor().slice(-20));
        expect(conversa().dataFetched).toBe(true);
      }
    );

    it('o que se perdeu numa queda aparece na seguinte, mesmo se a conferência da primeira falhou', async () => {
      await abrir();
      for (let i = 0; i < 5; i += 1) gravar(200000 + i);
      MessageApi.getPreviousMessages.mockRejectedValueOnce(new Error('rede'));
      await voltou();
      await aoVivo(200010);
      await voltou();

      expect(ids()).toEqual(idsDoServidor().slice(39));
    });

    it('duas quedas seguidas, a segunda antes de a primeira terminar de conferir', async () => {
      await abrir();
      await rolarParaCima();
      gravar(200000);
      const primeira = voltou();
      gravar(200010);
      await Promise.all([primeira, voltou()]);

      expect(ids()).toEqual(idsDoServidor().slice(19));
    });

    it('a página do histórico que chega durante a conferência continua na lista', async () => {
      await abrir();
      gravar(200000);
      await Promise.all([voltou(), rolarParaCima()]);

      expect(ids()).toEqual(idsDoServidor().slice(19));
    });

    it('a edição que chega durante a conferência não volta atrás, e a perdida na queda aparece', async () => {
      await abrir();
      const trocar = (id, content) => {
        const posicao = servidor.findIndex(item => item.id === id);
        servidor[posicao] = { ...servidor[posicao], content };
        ordenadas = [];
        return servidor[posicao];
      };
      trocar(58, 'editada na queda');
      const conferindo = voltou();
      store.dispatch('updateMessage', { ...servidor[58], content: 'ao vivo' });
      await conferindo;

      const texto = id => conversa().messages.find(m => m.id === id).content;
      expect(texto(58)).toBe('editada na queda');
      expect(texto(59)).toBe('ao vivo');
    });

    it('atualiza os dados da conversa e traduz o que chegou', async () => {
      await abrir();
      gravar(200000);
      gravarDados.mockClear();
      traduzir.mockClear();
      await voltou();

      expect(gravarDados).toHaveBeenCalledWith({
        id: CONVERSA,
        data: { contato: 1 },
      });
      expect(traduzir).toHaveBeenCalledWith(CONVERSA);
    });

    it('se só a busca do meio falhar, mostra as últimas, que já vieram', async () => {
      await abrir();
      for (let i = 0; i < 40; i += 1) gravar(200000 + i);
      const responderDeVerdade =
        MessageApi.getPreviousMessages.getMockImplementation();
      MessageApi.getPreviousMessages
        .mockImplementationOnce(responderDeVerdade)
        .mockRejectedValueOnce(new Error('rede'));
      await voltou();
      expect(ids()).toEqual(idsDoServidor().slice(-20));

      await rolarAteOComeco();
      expect(ids()).toEqual(idsDoServidor());
    });

    it('se a busca do meio falhar e não há nada novo, quem lê o histórico continua onde estava', async () => {
      await abrir();
      await rolarParaCima();
      await rolarParaCima();
      const naTela = ids();
      const responderDeVerdade =
        MessageApi.getPreviousMessages.getMockImplementation();
      MessageApi.getPreviousMessages
        .mockImplementationOnce(responderDeVerdade)
        .mockRejectedValueOnce(new Error('rede'));
      await voltou();

      expect(ids()).toEqual(naTela);
      expect(releuDoFim()).toBe(false);
    });

    it('a que chega ao vivo com horário anterior ao da última página não some', async () => {
      await abrir();
      for (let i = 0; i < 3; i += 1) gravar(200000 + i);
      const responderDeVerdade =
        MessageApi.getPreviousMessages.getMockImplementation();
      MessageApi.getPreviousMessages.mockImplementationOnce(async params => {
        const resposta = await responderDeVerdade(params);
        aoVivo(199999);
        return resposta;
      });
      await voltou();

      expect(ids()).toContain(64);
      expect(new Set(ids())).toEqual(new Set(idsDoServidor().slice(39)));
    });

    it('a conversa relida enquanto a conferência respondia fica como a releitura deixou', async () => {
      await abrir();
      await rolarParaCima();
      for (let i = 0; i < 30; i += 1) gravar(200000 + i);
      const responderDeVerdade =
        MessageApi.getPreviousMessages.getMockImplementation();
      let entregar;
      MessageApi.getPreviousMessages
        .mockImplementationOnce(responderDeVerdade)
        .mockImplementationOnce(async params => {
          const resposta = await responderDeVerdade(params);
          await new Promise(resolve => {
            entregar = resolve;
          });
          return resposta;
        });
      const conferindo = voltou();
      await vi.waitFor(() => expect(entregar).toBeDefined());
      await store.dispatch('relerDoFim', CONVERSA);
      entregar();
      await conferindo;

      expect(ids()).toEqual(idsDoServidor().slice(-20));
    });

    it('a conversa toda carregada volta a buscar as anteriores, que podem ter sido importadas', async () => {
      servidor = servidor.slice(-20);
      await abrir();
      expect(conversa().allMessagesLoaded).toBe(true);
      gravar(1);
      await voltou();
      expect(conversa().allMessagesLoaded).toBe(false);

      await rolarAteOComeco();
      expect(ids()).toEqual(idsDoServidor());
    });

    it('uma página antiga que chega depois da releitura não abre buraco', async () => {
      await abrir();
      await rolarParaCima();
      for (let i = 0; i < 1200; i += 1) gravar(200000 + i);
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

      await rolarParaCima();
      expect(ids()).toEqual(idsDoServidor().slice(-40));
    });
  });

  describe('mensagem que ainda não foi gravada', () => {
    const provisoria = (criadaEm, extra) =>
      store.commit(
        'ADD_MESSAGE',
        mensagem('uuid-1', criadaEm, { echo_id: 'uuid-1', ...extra })
      );

    it('a que falhou fica no lugar dela, e rolar continua trazendo o histórico', async () => {
      await abrir();
      provisoria(150000, { status: 'failed' });
      for (let i = 0; i < 1200; i += 1) gravar(200000 + i);
      await voltou();
      await voltou();
      expect(ids()).toContain('uuid-1');

      await rolarParaCima();
      expect(conversa().allMessagesLoaded).toBe(false);
      expect(ids().filter(id => id !== 'uuid-1')).toEqual(
        idsDoServidor().slice(-40)
      );
    });

    it.each([
      ['no mesmo segundo', 200000],
      ['com o relógio do computador atrasado', 199990],
      ['com o relógio do computador adiantado', 200010],
    ])(
      'a que está sendo enviada não aparece duas vezes quando a releitura traz a gravada antes da resposta: %s',
      async (_, relogio) => {
        await abrir();
        provisoria(relogio, { status: 'progress' });
        const gravada = gravar(200000);
        await store.dispatch('relerDoFim', CONVERSA);
        expect(ids()).toContain('uuid-1');

        store.commit('ADD_MESSAGE', { ...gravada, echo_id: 'uuid-1' });
        expect(ids()).toEqual(idsDoServidor().slice(-20));
      }
    );

    it('a que falhou e foi reenviada vai para o fim, e rolar continua trazendo o histórico', async () => {
      MessageApi.getPreviousMessages.mockRejectedValueOnce(new Error('rede'));
      await abrir();
      provisoria(100700, { status: 'failed' });
      for (let i = 0; i < 25; i += 1) gravar(200000 + i);
      await voltou();
      expect(ids()[0]).toBe('uuid-1');

      const reenviada = gravar(200100);
      store.commit('ADD_MESSAGE', { ...reenviada, echo_id: 'uuid-1' });
      expect(ids()).toEqual(idsDoServidor().slice(-21));

      await rolarAteOComeco();
      expect(ids()).toEqual(idsDoServidor());
    });

    it('o segundo aviso da enviada não a leva para depois das que chegaram', async () => {
      await abrir();
      const enviada = gravar(200000);
      store.dispatch('addMessage', enviada);
      aoVivo(200010);
      aoVivo(100005);
      const naTela = ids();
      store.commit('ADD_MESSAGE', { ...enviada, echo_id: 'uuid-1' });

      expect(ids()).toEqual(naTela);
    });

    it('o segundo aviso da enviada não a leva para depois da que ainda está enviando', async () => {
      await abrir();
      provisoria(200000);
      store.commit(
        'ADD_MESSAGE',
        mensagem('uuid-2', 200000, { echo_id: 'uuid-2' })
      );
      const primeira = { ...gravar(200001), echo_id: 'uuid-1' };
      store.commit('ADD_MESSAGE', primeira);
      aoVivo(200002);
      store.commit('ADD_MESSAGE', { ...primeira });

      expect(ids().slice(-3)).toEqual([61, 'uuid-2', 62]);
    });

    it('duas enviadas em seguida ficam na ordem em que foram escritas', async () => {
      await abrir();
      provisoria(200000);
      store.commit(
        'ADD_MESSAGE',
        mensagem('uuid-2', 200000, { echo_id: 'uuid-2' })
      );
      const primeira = gravar(200001);
      store.commit('ADD_MESSAGE', { ...primeira, echo_id: 'uuid-1' });
      expect(ids().slice(-2)).toEqual([61, 'uuid-2']);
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
      const doLink = ids().slice(0, 1000);
      gravar(900010);
      gravar(202400.5);
      await voltou();
      expect(ids().slice(0, 1000)).toEqual(doLink);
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

    it('no mesmo segundo da última da memória, não perde a última', async () => {
      // A API ordena pela fração de segundo, que o aviso não traz.
      const ultima = servidor.at(-1);
      gravar(ultima.created_at);
      MessageApi.getPreviousMessages.mockResolvedValueOnce({
        data: { meta: {}, payload: [...servidor.slice(49, 59), servidor[60]] },
      });
      await abrir('50');

      expect(ids().slice(-2)).toEqual([61, 60]);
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
