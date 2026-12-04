import MessagesView from 'dashboard/components/widgets/conversation/MessagesView.vue';

// O link da busca com mais de 1000 mensagens depois da procurada deixa um trecho por buscar (#3359). Métodos do
// MessagesView sobre um "this" de mentira.
const { methods } = MessagesView;

const ALTURA = 500;

const linha = (painel, id, topo) => {
  const item = document.createElement('li');
  item.id = `message${id}`;
  item.getBoundingClientRect = () => ({ top: topo, bottom: topo + 50 });
  painel.appendChild(item);
};

const contexto = ({ pele = 'whatsapp', lacunaApos = 2 } = {}) => {
  const painel = document.createElement('ul');
  painel.getBoundingClientRect = () => ({ top: 0, bottom: ALTURA });
  Object.defineProperty(painel, 'clientHeight', { value: ALTURA });
  document.body.appendChild(painel);
  const ctx = {
    pele,
    conversationPanel: painel,
    emailNovo: false,
    currentChat: {
      id: 9,
      dataFetched: true,
      lacunaApos,
      messages: [{ id: 1 }, { id: 2 }, { id: 9 }],
    },
    $nextTick: fn => Promise.resolve().then(fn),
    $store: {
      dispatch: vi.fn(async acao => {
        if (acao === 'relerDoFim') ctx.currentChat.lacunaApos = null;
      }),
    },
  };
  Object.entries(methods).forEach(([nome, metodo]) => {
    ctx[nome] = metodo.bind(ctx);
  });
  ctx.scrollToBottom = vi.fn();
  ctx.fetchPreviousMessages = vi.fn();
  ctx.makeMessagesRead = vi.fn();
  return ctx;
};

const rolar = ctx => ctx.handleScroll({ target: ctx.conversationPanel });
const assentar = () =>
  new Promise(resolve => {
    setTimeout(resolve);
  });

describe('trecho por buscar na tela', () => {
  afterEach(() => {
    document.body.innerHTML = '';
  });

  it.each([
    ['na tela', 100, 1],
    ['a uma tela de aparecer', ALTURA + 400, 1],
    ['longe, mais abaixo', ALTURA * 3, 0],
    ['que já passou, acima da tela', -200, 0],
  ])('com a última antes dele %s', (_, topo, vezes) => {
    const ctx = contexto();
    linha(ctx.conversationPanel, 2, topo);
    rolar(ctx);

    expect(ctx.$store.dispatch).toHaveBeenCalledTimes(vezes);
    if (vezes) {
      expect(ctx.$store.dispatch).toHaveBeenCalledWith('carregarLacuna', 9);
    }
  });

  it('a última antes dele é escondida: vale a anterior que aparece', () => {
    const ctx = contexto();
    linha(ctx.conversationPanel, 1, 100);
    rolar(ctx);

    expect(ctx.$store.dispatch).toHaveBeenCalledWith('carregarLacuna', 9);
  });

  it('não pede de novo enquanto busca, e tenta outra vez se a rede falhar', async () => {
    const ctx = contexto();
    linha(ctx.conversationPanel, 2, 100);
    ctx.$store.dispatch.mockRejectedValueOnce(new Error('rede'));
    rolar(ctx);
    rolar(ctx);
    expect(ctx.$store.dispatch).toHaveBeenCalledTimes(1);

    await assentar();
    rolar(ctx);
    expect(ctx.$store.dispatch).toHaveBeenCalledTimes(2);
  });

  it('sem trecho por buscar, rolar não pede nada', () => {
    const ctx = contexto({ lacunaApos: null });
    linha(ctx.conversationPanel, 2, 100);
    rolar(ctx);

    expect(ctx.$store.dispatch).not.toHaveBeenCalled();
  });

  it.each(['whatsapp', null])(
    'ao ir para o fim, relê as últimas antes de descer (pele: %s)',
    async pele => {
      const ctx = contexto({ pele });
      ctx.naoLidasDaPele = { conversaId: 9, pronta: true };
      ctx.faixaDaPele = ctx.naoLidasDaPele;
      ctx.ultimaDaPele = 2;
      ctx.onScrollToMessage();
      await assentar();

      expect(ctx.$store.dispatch).toHaveBeenCalledWith('relerDoFim', 9);
      expect(ctx.scrollToBottom).toHaveBeenCalledTimes(1);
    }
  );

  it.each(['whatsapp', null])(
    'a conversa relida na volta da conexão vai para o fim, mesmo com quem lia o histórico (pele: %s)',
    async pele => {
      const ctx = contexto({ pele, lacunaApos: null });
      ctx.faixaDaPele = { conversaId: 9, pronta: true };
      ctx.naoLidasDaPele = ctx.faixaDaPele;
      Object.defineProperty(ctx.conversationPanel, 'scrollHeight', {
        value: ALTURA * 10,
      });
      ctx.onScrollToMessage({
        conversationId: 9,
        voltaDaConexao: true,
        releuDoFim: true,
      });
      await assentar();

      expect(ctx.scrollToBottom).toHaveBeenCalledTimes(1);
    }
  );

  it.each(['whatsapp', null])(
    '#3326: relida sem ninguém olhando, a conversa vai para o fim e continua não lida (pele: %s)',
    async pele => {
      const ctx = contexto({ pele, lacunaApos: null });
      ctx.faixaDaPele = { conversaId: 9, pronta: true };
      const aviso = { conversationId: 9, releuDoFim: true };
      ctx.onScrollToMessage({ ...aviso, marcarLida: false });
      await assentar();
      expect(ctx.scrollToBottom).toHaveBeenCalledTimes(1);
      expect(ctx.makeMessagesRead).not.toHaveBeenCalled();

      ctx.onScrollToMessage(aviso);
      expect(ctx.makeMessagesRead).toHaveBeenCalledTimes(1);
    }
  );

  it.each([
    ['estava no fim, desce até o que chegou', 'whatsapp', 0, ALTURA * 12],
    ['estava quase no fim, desce até o que chegou', null, 200, ALTURA * 12],
    ['lia o histórico, fica onde está', 'whatsapp', 900, ALTURA * 9 - 900],
    ['estava no fim, desce até o que chegou', null, 0, ALTURA * 12],
    ['lia o histórico, fica onde está', null, 900, ALTURA * 9 - 900],
  ])(
    'na volta da conexão, quem %s (pele: %s, a %i px do fim)',
    async (_, pele, distancia, esperado) => {
      const ctx = contexto({ pele, lacunaApos: null });
      const painel = ctx.conversationPanel;
      let altura = ALTURA * 10;
      Object.defineProperty(painel, 'scrollHeight', { get: () => altura });
      painel.scrollTop = altura - ALTURA - distancia;
      rolar(ctx);
      altura = ALTURA * 12;
      ctx.onScrollToMessage({
        conversationId: 9,
        voltaDaConexao: true,
        releuDoFim: false,
      });
      await assentar();

      expect(painel.scrollTop).toBe(esperado);
      expect(ctx.scrollToBottom).not.toHaveBeenCalled();
      // A última da queda não é nova para o próximo aviso da conversa (etiqueta, por exemplo).
      expect(ctx.ultimaDaPele).toBe(9);
    }
  );

  it('na volta da conexão, a conversa curta busca as anteriores sem rolar', async () => {
    const ctx = contexto({ lacunaApos: null });
    ctx.fetchPreviousMessages = methods.fetchPreviousMessages.bind(ctx);
    ctx.onScrollToMessage({ conversationId: 9, voltaDaConexao: true });
    await assentar();

    expect(ctx.$store.dispatch).toHaveBeenCalledWith('fetchPreviousMessages', {
      conversationId: 9,
      before: 1,
    });
  });

  it('rolar para cima parte da primeira gravada, e não da que falhou ao enviar', async () => {
    const ctx = contexto({ lacunaApos: null });
    ctx.currentChat.messages.unshift({ id: 'uuid-1', status: 'failed' });
    ctx.fetchPreviousMessages = methods.fetchPreviousMessages.bind(ctx);
    await ctx.fetchPreviousMessages(0);
    await ctx.carregarAnterioresNaPele();

    expect(ctx.$store.dispatch.mock.calls).toEqual([
      ['fetchPreviousMessages', { conversationId: 9, before: 1 }],
      ['fetchPreviousMessages', { conversationId: 9, before: 1 }],
    ]);
  });

  it('sem rede, desce até a última que já veio', async () => {
    const ctx = contexto();
    ctx.$store.dispatch.mockRejectedValueOnce(new Error('rede'));
    await ctx.irParaOFim();

    expect(ctx.scrollToBottom).toHaveBeenCalledTimes(1);
  });

  it('trocou de conversa durante a releitura: não mexe na nova', async () => {
    const ctx = contexto();
    const indo = ctx.irParaOFim();
    ctx.currentChat = { id: 12, messages: [] };
    await indo;

    expect(ctx.scrollToBottom).not.toHaveBeenCalled();
  });
});
