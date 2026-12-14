import { createStore } from 'vuex';
import { mount, flushPromises } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import conversations from 'dashboard/store/modules/conversations';
import MessageApi from 'dashboard/api/inbox/message';
import MessagesView from 'dashboard/components/widgets/conversation/MessagesView.vue';
import HistoricoQueNaoAbriu from '../HistoricoQueNaoAbriu.vue';

vi.mock('shared/helpers/mitt', () => ({
  emitter: { emit: vi.fn(), on: vi.fn(), off: vi.fn() },
}));
vi.mock('dashboard/api/inbox/message', () => ({
  default: { url: '/mensagens', getPreviousMessages: vi.fn() },
}));

import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';

withFullI18n('pt_BR');

// #3561: em 09/12 o histórico da conversa 538 (conta 24) voltava 500 e a tela girava para sempre.
const CONVERSA = 538;
const erro500 = () =>
  Promise.reject(
    Object.assign(new Error('500'), { response: { status: 500 } })
  );
const historico = payload => Promise.resolve({ data: { meta: {}, payload } });

const novaLoja = ({ tentarHistoricoDeNovo } = {}) =>
  createStore({
    modules: {
      conversations: {
        ...conversations,
        actions: {
          ...conversations.actions,
          autoTranslateMessages: () => {},
          ...(tentarHistoricoDeNovo && { tentarHistoricoDeNovo }),
        },
        state: {
          ...conversations.state,
          allConversations: [{ id: CONVERSA, messages: [{ id: 100 }] }],
          selectedChatId: null,
          attachments: {},
        },
      },
      conversationMetadata: {
        namespaced: true,
        mutations: { SET_CONVERSATION_METADATA: () => {} },
      },
    },
  });

describe('histórico que não abriu (#3561): a loja', () => {
  let store;
  const conversa = () => store.state.conversations.allConversations[0];
  const abrir = () => store.dispatch('setActiveChat', { data: conversa() });

  beforeEach(() => {
    vi.clearAllMocks();
    store = novaLoja();
  });

  it('o erro do servidor marca a conversa, em vez de deixá-la carregando para sempre', async () => {
    MessageApi.getPreviousMessages.mockImplementationOnce(erro500);

    await abrir();

    expect(conversa().dataFetched).toBeUndefined();
    expect(conversa().historicoFalhou).toEqual({ after: undefined });
  });

  it('a nova tentativa que dá certo traz as mensagens, tira a marca e leva a tela para o fim', async () => {
    MessageApi.getPreviousMessages
      .mockImplementationOnce(erro500)
      .mockImplementationOnce(erro500)
      .mockImplementationOnce(() => historico([{ id: 99 }]));
    await abrir();

    expect(await store.dispatch('tentarHistoricoDeNovo', CONVERSA)).toBe(false);
    expect(conversa().historicoFalhou).toBeTruthy();
    expect(emitter.emit).not.toHaveBeenCalledWith(
      BUS_EVENTS.SCROLL_TO_MESSAGE,
      expect.anything()
    );

    expect(await store.dispatch('tentarHistoricoDeNovo', CONVERSA)).toBe(true);
    expect(conversa().messages.map(({ id }) => id)).toEqual([99, 100]);
    expect(conversa().dataFetched).toBe(true);
    expect(conversa().historicoFalhou).toBeNull();
    expect(emitter.emit).toHaveBeenCalledWith(BUS_EVENTS.SCROLL_TO_MESSAGE, {
      conversationId: CONVERSA,
    });
  });

  it('a mensagem do link (#3359) é pedida de novo na nova tentativa', async () => {
    MessageApi.getPreviousMessages
      .mockImplementationOnce(erro500)
      .mockImplementationOnce(() => historico([{ id: 90 }, { id: 95 }]));
    await store.dispatch('setActiveChat', { data: conversa(), after: '90' });

    expect(conversa().historicoFalhou).toEqual({ after: '90' });

    await store.dispatch('tentarHistoricoDeNovo', CONVERSA);

    const [, pedido] = MessageApi.getPreviousMessages.mock.calls.map(
      ([params]) => params
    );
    expect(pedido).toMatchObject({ after: '90', before: 100 });
    // Não força a mensagem do primeiro link: a tela vai até a pedida por último, que ela guardou (Codex, #3561).
    expect(emitter.emit).toHaveBeenCalledWith(BUS_EVENTS.SCROLL_TO_MESSAGE, {
      conversationId: CONVERSA,
    });
  });

  it('a lista que se atualiza não apaga o aviso da conversa aberta (o carregando voltaria a girar)', async () => {
    MessageApi.getPreviousMessages.mockImplementationOnce(erro500);
    await abrir();

    store.commit('SET_ALL_CONVERSATION', [
      { id: CONVERSA, messages: [{ id: 100 }], meta: {} },
    ]);
    store.commit('REPLACE_CONVERSATION_LIST', [
      { id: CONVERSA, messages: [{ id: 100 }], meta: {} },
    ]);

    expect(conversa().historicoFalhou).toEqual({ after: undefined });
  });

  it('reabrir a conversa é tentativa nova: o aviso sai enquanto carrega', async () => {
    MessageApi.getPreviousMessages.mockImplementationOnce(erro500);
    await abrir();
    let responder;
    MessageApi.getPreviousMessages.mockImplementationOnce(
      () =>
        new Promise(resolve => {
          responder = resolve;
        })
    );

    const reabrindo = abrir();

    expect(conversa().historicoFalhou).toBeNull();
    responder({ data: { meta: {}, payload: [] } });
    await reabrindo;
    expect(conversa().dataFetched).toBe(true);
  });
});

describe('histórico que não abriu (#3561): a conversa na tela', () => {
  const { shouldShowSpinner, historicoFalhou } = MessagesView.computed;
  const tela = currentChat => {
    const ctx = {
      currentChat,
      listLoadingStatus: true,
      isLoadingPrevious: false,
    };
    ctx.historicoFalhou = historicoFalhou.call(ctx);
    return ctx;
  };

  it('carregando enquanto busca; o aviso, e não o carregando, quando falhou', () => {
    const buscando = tela({ id: CONVERSA, messages: [] });
    const falhou = tela({
      id: CONVERSA,
      messages: [],
      historicoFalhou: { after: undefined },
    });

    expect(shouldShowSpinner.call(buscando)).toBe(true);
    expect(buscando.historicoFalhou).toBe(false);
    expect(shouldShowSpinner.call(falhou)).toBe(false);
    expect(falhou.historicoFalhou).toBe(true);
  });

  it('com o histórico já na tela, nada de aviso', () => {
    const carregada = tela({
      id: CONVERSA,
      messages: [],
      dataFetched: true,
      historicoFalhou: { after: '90' },
    });

    expect(carregada.historicoFalhou).toBe(false);
  });
});

describe('histórico que não abriu (#3561): o pedido de mensagem espera a recuperação', () => {
  const { onScrollToMessage, citadaDestaConversa } = MessagesView.methods;
  const tela = ({ pele = false } = {}) => {
    const ctx = {
      currentChat: { id: CONVERSA },
      historicoFalhou: true,
      pele,
      citadaPendente: null,
      $nextTick: fazer => fazer(),
      irParaCitada: vi.fn(),
      irParaOFim: vi.fn(),
      rolarNaPele: vi.fn(),
      makeMessagesRead: vi.fn(),
    };
    ctx.citadaDestaConversa = citadaDestaConversa.bind(ctx);
    ctx.aoRolar = onScrollToMessage.bind(ctx);
    return ctx;
  };

  it('sem a pele: o link aberto durante o erro não busca nem alerta; a recuperação leva até ele', () => {
    const ctx = tela();

    ctx.aoRolar({ messageId: '90', conversationId: CONVERSA });
    ctx.aoRolar({ messageId: '95', conversationId: CONVERSA });
    expect(ctx.irParaCitada).not.toHaveBeenCalled();
    expect(ctx.makeMessagesRead).not.toHaveBeenCalled();

    ctx.historicoFalhou = false;
    ctx.aoRolar({ conversationId: CONVERSA });

    // A pedida por último, não a do primeiro link (Codex, #3561).
    expect(ctx.irParaCitada).toHaveBeenCalledWith('95');
    expect(ctx.irParaOFim).not.toHaveBeenCalled();
    expect(ctx.citadaPendente).toBeNull();
  });

  it('sem pedido de mensagem, a recuperação vai para o fim', () => {
    const ctx = tela();
    ctx.historicoFalhou = false;

    ctx.aoRolar({ conversationId: CONVERSA });

    expect(ctx.irParaOFim).toHaveBeenCalled();
  });

  it('com a pele: o pedido fica guardado para o rolarNaPele, que a recuperação chama sem mensagem', () => {
    const ctx = tela({ pele: true });

    ctx.aoRolar({ messageId: '90', conversationId: CONVERSA });
    expect(ctx.rolarNaPele).not.toHaveBeenCalled();
    expect(ctx.citadaDestaConversa()).toBe('90');

    ctx.historicoFalhou = false;
    ctx.aoRolar({ conversationId: CONVERSA });

    expect(ctx.rolarNaPele).toHaveBeenCalledWith('');
  });
});

describe('histórico que não abriu (#3561): o aviso', () => {
  let tentar;
  let wrapper;

  const montar = (props = {}) => {
    wrapper = mount(HistoricoQueNaoAbriu, {
      props: { conversationId: CONVERSA, ...props },
      global: { plugins: [novaLoja({ tentarHistoricoDeNovo: tentar })] },
    });
  };
  const proxima = () => wrapper.find('[data-proxima]').text();
  const passar = async segundos => {
    await vi.advanceTimersByTimeAsync(segundos * 1000);
    await flushPromises();
  };

  beforeEach(() => {
    vi.useFakeTimers();
    tentar = vi.fn().mockResolvedValue(false);
  });
  afterEach(() => {
    wrapper?.unmount();
    vi.useRealTimers();
  });

  it('diz o que houve em palavras simples, com o botão e a próxima tentativa', () => {
    montar({ podeResponder: true });

    expect(wrapper.text()).toContain(
      'As mensagens anteriores desta conversa não abriram'
    );
    expect(wrapper.text()).toContain('você pode responder aqui embaixo');
    expect(wrapper.find('[data-tentar-agora]').text()).toBe('Tentar agora');
    expect(proxima()).toBe('Tentando de novo em 5 segundos');
  });

  it('quem só lê não é mandado responder', () => {
    montar({ podeResponder: false });

    expect(wrapper.text()).not.toContain('responder');
  });

  it('tenta sozinho, com esperas que crescem até um minuto', async () => {
    montar();
    expect(wrapper.text()).not.toContain('fale com o suporte');

    await passar(4);
    expect(tentar).not.toHaveBeenCalled();
    expect(proxima()).toBe('Tentando de novo em 1 segundo');

    await passar(1);
    expect(tentar).toHaveBeenCalledTimes(1);
    expect(tentar.mock.calls[0][1]).toBe(CONVERSA);
    expect(proxima()).toBe('Tentando de novo em 10 segundos');

    await passar(10);
    await passar(20);
    await passar(40);
    await passar(60);
    expect(tentar).toHaveBeenCalledTimes(5);
    // Uns dois minutos sem abrir: o aviso diz quem resolve, sem prometer que alguém já foi avisado.
    expect(wrapper.text()).toContain('fale com o suporte');
    expect(proxima()).toBe('Tentando de novo em 60 segundos');
    await passar(60);
    expect(tentar).toHaveBeenCalledTimes(6);
  });

  it('o botão tenta na hora, mostra que está tentando e não pede duas vezes', async () => {
    let responder;
    tentar.mockImplementationOnce(
      () =>
        new Promise(resolve => {
          responder = resolve;
        })
    );
    montar();

    await wrapper.find('[data-tentar-agora]').trigger('click');
    await wrapper.find('[data-tentar-agora]').trigger('click');

    expect(tentar).toHaveBeenCalledTimes(1);
    expect(proxima()).toBe('Tentando abrir…');
    responder(false);
    await flushPromises();
    // O toque que não resolveu tem resposta: o botão não parece quebrado.
    expect(proxima()).toBe('Ainda não abriu. Tentando de novo em 10 segundos');
    await passar(10);
    expect(proxima()).toBe('Tentando de novo em 20 segundos');
  });

  it('demorando, quem pode responder continua sabendo disso, e o "ainda não abriu" não se repete', async () => {
    montar({ podeResponder: true });
    const tocar = async () => {
      await wrapper.find('[data-tentar-agora]').trigger('click');
      await flushPromises();
    };

    await tocar();
    await tocar();
    await tocar();
    await tocar();

    expect(wrapper.text()).toContain('Você pode responder aqui embaixo');
    expect(wrapper.text()).toContain('fale com o suporte');
    expect(proxima()).toBe('Tentando de novo em 60 segundos');
  });

  it('o leitor de tela ouve o toque e a falha dele, não a tentativa sozinha de minuto em minuto', async () => {
    let responder;
    tentar.mockImplementation(
      () =>
        new Promise(resolve => {
          responder = resolve;
        })
    );
    montar();
    const anuncio = () =>
      wrapper.find('[role="status"] .sr-only').exists()
        ? wrapper.find('[role="status"] .sr-only').text()
        : '';

    await passar(5);
    expect(anuncio()).toBe('');
    responder(false);
    await flushPromises();

    await wrapper.find('[data-tentar-agora]').trigger('click');
    expect(anuncio()).toBe('Tentando abrir…');
    responder(false);
    await flushPromises();
    expect(anuncio()).toBe('Ainda não abriu.');
  });

  it('carregou: para de tentar', async () => {
    tentar.mockResolvedValue(true);
    montar();

    await passar(5);
    await passar(120);

    expect(tentar).toHaveBeenCalledTimes(1);
  });

  it('saiu da conversa: para de tentar', async () => {
    montar();
    wrapper.unmount();
    wrapper = null;

    await passar(120);

    expect(tentar).not.toHaveBeenCalled();
  });
});
