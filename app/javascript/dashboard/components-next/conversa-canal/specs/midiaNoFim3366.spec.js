import { nextTick, reactive, watch } from 'vue';
import MessagesView from 'dashboard/components/widgets/conversation/MessagesView.vue';
import { seguirMidia } from '../midiaNoFim';

// A foto, o vídeo e a figurinha só ganham altura depois de carregar, e ninguém rolava de novo (#3366).
const VISIVEL = 400;

const quadros = [];
const passarQuadro = () => quadros.splice(0).forEach(fn => fn());

const painelCom = altura => {
  const painel = document.createElement('ul');
  let topo = 0;
  let total = altura;
  Object.defineProperties(painel, {
    clientHeight: { value: VISIVEL },
    scrollHeight: { get: () => total },
    // O navegador não passa do fim, e só avisa quando a posição muda.
    scrollTop: {
      get: () => topo,
      set: valor => {
        topo = Math.max(0, Math.min(valor, total - VISIVEL));
      },
    },
  });
  painel.crescer = mais => {
    total += mais;
  };
  // A mudança da lista só aumenta o painel quando o Vue redesenha, depois que a tela foi avisada.
  painel.naProximaTela = mais => nextTick(() => painel.crescer(mais));
  painel.rolarAte = valor => {
    painel.scrollTop = valor;
    painel.dispatchEvent(new Event('scroll'));
  };
  painel.carregar = (tipo = 'load', tag = 'img') => {
    const midia = document.createElement(tag);
    painel.appendChild(midia);
    midia.dispatchEvent(new Event(tipo));
    passarQuadro();
  };
  document.body.appendChild(painel);
  return painel;
};

describe('mídia que carrega na conversa (#3366)', () => {
  let aoCrescer;
  let painel;
  let seguidor;

  beforeEach(() => {
    vi.stubGlobal('requestAnimationFrame', fn => quadros.push(fn));
    painel = painelCom(1000);
    aoCrescer = vi.fn();
    seguidor = seguirMidia(painel, aoCrescer);
    painel.scrollTop = 1000;
    seguidor.chegouAoFim();
  });

  afterEach(() => {
    vi.unstubAllGlobals();
    quadros.length = 0;
    document.body.innerHTML = '';
  });

  it.each([
    ['foto ou figurinha', 'load', 'img'],
    ['vídeo', 'loadedmetadata', 'video'],
  ])('com a conversa no fim, %s desce', (_, tipo, tag) => {
    painel.crescer(300);
    painel.carregar(tipo, tag);
    expect(aoCrescer).toHaveBeenCalledTimes(1);
  });

  it('o aviso da rolagem até o fim pode chegar com a foto já alta', () => {
    painel.crescer(300);
    painel.dispatchEvent(new Event('scroll'));
    painel.carregar();
    expect(aoCrescer).toHaveBeenCalledTimes(1);
  });

  it.each([200, 590])('quem subiu fica onde está (%i de 600)', topo => {
    painel.rolarAte(topo);
    painel.crescer(300);
    painel.carregar();
    expect(aoCrescer).not.toHaveBeenCalled();
  });

  it('quem subiu e voltou ao fim volta a acompanhar', () => {
    painel.rolarAte(200);
    painel.rolarAte(590);
    painel.carregar();
    expect(aoCrescer).toHaveBeenCalledTimes(1);
  });

  describe('a conversa foi levada a um lugar (faixa de não lidas, citação, link)', () => {
    beforeEach(() => {
      painel.rolarAte(100);
      seguidor.foiLevada();
      // A rolagem até o lugar pode passar do fim de agora, com as fotos seguintes ainda sem altura.
      painel.rolarAte(600);
    });

    it('a mídia que carrega não tira a pessoa de lá', () => {
      painel.carregar();
      expect(aoCrescer).not.toHaveBeenCalled();
    });

    it.each(['wheel', 'touchstart', 'pointerdown', 'keydown'])(
      'volta a acompanhar quando a pessoa rola até o fim (%s)',
      gesto => {
        painel.dispatchEvent(new Event(gesto));
        painel.rolarAte(500);
        painel.rolarAte(600);
        painel.carregar();
        expect(aoCrescer).toHaveBeenCalledTimes(1);
      }
    );
  });

  it('a foto menor que o lugar dela faz o navegador recuar: a pessoa continua no fim', () => {
    // Uma foto encolhe e a última cresce antes do aviso da rolagem.
    painel.crescer(-100);
    painel.scrollTop = 500;
    painel.crescer(200);
    painel.dispatchEvent(new Event('scroll'));
    painel.carregar();
    expect(aoCrescer).toHaveBeenCalledTimes(1);
  });

  it('aberta na faixa e já no fim, o clique sem rolar não muda nada; subir deixa a faixa e o fim', () => {
    seguidor.foiLevada(() => {});
    painel.dispatchEvent(new Event('pointerdown'));
    painel.dispatchEvent(new Event('click'));
    passarQuadro();
    expect(seguidor.naFaixaENoFim()).toBe(true);

    painel.rolarAte(300);
    expect(seguidor.naFaixaENoFim()).toBe(false);
    expect(seguidor.estaNoFim()).toBe(false);
  });

  it('aberta na faixa, o "Ler mais" também deixa a pessoa onde está', () => {
    const voltar = vi.fn();
    seguidor.foiLevada(voltar);
    painel.dispatchEvent(new Event('pointerdown'));
    painel.dispatchEvent(new Event('click'));
    painel.crescer(900);
    passarQuadro();
    painel.carregar();
    expect(voltar).not.toHaveBeenCalled();
    expect(aoCrescer).not.toHaveBeenCalled();
  });

  it('a faixa que sai da tela não tira do fim quem estava nele', () => {
    seguidor.foiLevada(() => {});
    painel.dispatchEvent(new Event('pointerdown'));
    painel.crescer(-50);
    painel.rolarAte(550);
    expect(seguidor.estaNoFim()).toBe(true);
  });

  it('quem sobe entre o aviso da mídia e o quadro seguinte fica onde está', () => {
    const midia = document.createElement('img');
    painel.appendChild(midia);
    midia.dispatchEvent(new Event('load'));
    painel.rolarAte(200);
    passarQuadro();
    expect(aoCrescer).not.toHaveBeenCalled();
  });

  it('quem abriu um "Ler mais" no fim não é puxado pela foto que chega depois', () => {
    painel.dispatchEvent(new Event('pointerdown'));
    painel.dispatchEvent(new Event('click'));
    painel.crescer(900);
    passarQuadro();
    painel.carregar();
    expect(aoCrescer).not.toHaveBeenCalled();
    expect(seguidor.estaNoFim()).toBe(false);
  });

  it('o clique que não muda a altura mantém a conversa no fim', () => {
    painel.dispatchEvent(new Event('pointerdown'));
    painel.dispatchEvent(new Event('click'));
    passarQuadro();
    expect(seguidor.estaNoFim()).toBe(true);
  });

  it('a mídia que muda a altura põe a conversa de novo no lugar em que foi levada', () => {
    const voltar = vi.fn();
    seguidor.foiLevada(voltar);
    painel.carregar();
    expect(voltar).toHaveBeenCalledTimes(1);

    painel.dispatchEvent(new Event('wheel'));
    painel.rolarAte(300);
    painel.carregar();
    expect(voltar).toHaveBeenCalledTimes(1);
    expect(aoCrescer).not.toHaveBeenCalled();
  });

  it('ao fechar a conversa, para de ouvir e esquece o que estava a caminho', () => {
    const midia = document.createElement('img');
    painel.appendChild(midia);
    midia.dispatchEvent(new Event('load'));
    seguidor.parar();
    passarQuadro();
    painel.carregar();
    expect(aoCrescer).not.toHaveBeenCalled();
  });
});

describe('a tela da conversa com mídia que carrega (#3366)', () => {
  const { methods } = MessagesView;

  const contexto = (extra = {}) => {
    const painel = painelCom(1000);
    const ctx = {
      $el: document.createElement('div'),
      emailNovo: false,
      unreadMessageCount: 0,
      isLoadingPrevious: false,
      listLoadingStatus: true,
      currentChat: { id: 9, dataFetched: true, messages: [{ id: 1 }] },
      $nextTick: fn => Promise.resolve().then(fn),
      ...extra,
    };
    Object.entries(methods).forEach(([nome, metodo]) => {
      ctx[nome] = metodo.bind(ctx);
    });
    ctx.makeMessagesRead = vi.fn();
    painel.className = 'conversation-panel';
    ctx.$el.appendChild(painel);
    document.body.appendChild(ctx.$el);
    ctx.addScrollListener();
    return { ctx, painel };
  };

  const assentar = () =>
    new Promise(resolve => {
      setTimeout(resolve);
    });

  beforeEach(() => {
    vi.stubGlobal('requestAnimationFrame', fn => quadros.push(fn));
  });

  afterEach(() => {
    vi.unstubAllGlobals();
    quadros.length = 0;
    document.body.innerHTML = '';
  });

  it('a foto enviada aparece inteira', async () => {
    const { ctx, painel } = contexto();
    await assentar();
    ctx.onScrollToMessage();
    await assentar();
    // A provisória vira a foto, que ganha altura ao carregar.
    painel.crescer(330);
    painel.carregar();

    expect(painel.scrollTop).toBe(930);
  });

  it('a segunda foto também, e o fechamento da tela para tudo', async () => {
    const { ctx, painel } = contexto();
    await assentar();
    painel.crescer(330);
    painel.carregar();
    painel.crescer(330);
    painel.dispatchEvent(new Event('scroll'));
    painel.carregar();
    expect(painel.scrollTop).toBe(1260);

    ctx.removeScrollListener();
    painel.crescer(330);
    painel.carregar();
    expect(painel.scrollTop).toBe(1260);
  });

  it('quem lê o histórico não é levado ao fim', async () => {
    const { painel } = contexto();
    await assentar();
    painel.rolarAte(150);
    painel.crescer(330);
    painel.carregar();

    expect(painel.scrollTop).toBe(150);
  });

  it('depois de levada à faixa, a mensagem nova leva ao fim e a foto seguinte acompanha', async () => {
    const { ctx, painel } = contexto();
    await assentar();
    ctx.seguidorDeMidia.foiLevada(() => {});
    ctx.scrollToBottom();
    expect(ctx.seguidorDeMidia.estaNoFim()).toBe(true);

    ctx.seguidorDeMidia.foiLevada(() => {});
    ctx.estavaPertoDoFim = true;
    painel.crescer(400);
    ctx.onScrollToMessage({ conversationId: 9, voltaDaConexao: true });
    await assentar();
    expect(painel.scrollTop).toBe(1000);
    expect(ctx.seguidorDeMidia.estaNoFim()).toBe(true);
  });

  it('a faixa que some com a conversa no fim não deixa a última cortada', async () => {
    const { ctx, painel } = contexto({ $nextTick: nextTick });
    await assentar();
    const faixa = document.createElement('li');
    faixa.setAttribute('data-faixa-nao-lidas', '');
    Object.defineProperty(faixa, 'offsetTop', { value: 800 });
    painel.appendChild(faixa);
    ctx.naoLidasDaPele = { conversaId: 9, pronta: true, primeiraNaoLida: 1 };
    const saindo = ctx.dispensarFaixaDaPele(9);
    // O painel encolhe, e o navegador recua a rolagem sozinho.
    painel.crescer(-50);
    painel.scrollTop = 550;
    await saindo;

    expect(painel.scrollTop).toBe(550);
  });

  it('quem responde com a faixa na tela vê a própria mensagem, e a foto enviada também', async () => {
    const { ctx, painel } = contexto({ $nextTick: nextTick });
    await assentar();
    const faixa = document.createElement('li');
    faixa.setAttribute('data-faixa-nao-lidas', '');
    Object.defineProperty(faixa, 'offsetTop', { value: 156 });
    painel.appendChild(faixa);
    ctx.naoLidasDaPele = { conversaId: 9, pronta: true, primeiraNaoLida: 1 };
    ctx.irParaAFaixa(faixa);
    expect(painel.scrollTop).toBe(100);

    // O envio leva ao fim e, na mesma hora, dispensa a faixa.
    painel.crescer(80);
    ctx.onScrollToMessage();
    const saindo = ctx.dispensarFaixaDaPele(9);
    painel.naProximaTela(-50);
    await saindo;
    await assentar();
    expect(painel.scrollTop).toBe(630);

    painel.dispatchEvent(new Event('scroll'));
    painel.crescer(330);
    painel.carregar();
    expect(painel.scrollTop).toBe(960);
  });

  it('a faixa que já saiu não leva a conversa a lugar nenhum', async () => {
    const { ctx, painel } = contexto();
    await assentar();
    painel.rolarAte(150);
    const faixa = document.createElement('li');
    ctx.irParaAFaixa(faixa);
    expect(painel.scrollTop).toBe(150);
  });

  it('o botão de descer chega ao fim mesmo com a foto carregando no caminho', async () => {
    const { ctx, painel } = contexto();
    await assentar();
    painel.rolarAte(150);
    painel.dispatchEvent(new Event('pointerdown'));
    ctx.descerPeloBotao();
    painel.dispatchEvent(new Event('click'));
    passarQuadro();
    painel.rolarAte(400);
    painel.crescer(330);
    painel.carregar();

    expect(painel.scrollTop).toBe(930);
  });

  describe('a lista muda sem mensagem nova (edição, álbum que chega, registro escondido)', () => {
    const observar = ctx => {
      const { handler, deep } = MessagesView.watch['currentChat.messages'];
      ctx.currentChat = reactive(ctx.currentChat);
      return watch(() => ctx.currentChat.messages, handler.bind(ctx), { deep });
    };
    const trocar = lista => lista.splice(0, 1, { id: 1, content: 'editada' });
    const entrar = lista => lista.push({ id: 2, message_type: 2 });

    it.each([
      ['troca no lugar', 'no fim continua no fim', trocar, 600, 800],
      ['troca no lugar', 'no histórico fica onde está', trocar, 150, 150],
      ['entra no fim', 'no fim continua no fim', entrar, 600, 800],
      ['entra no fim', 'no histórico fica onde está', entrar, 150, 150],
    ])('%s: quem está %s', async (_, __, mudar, topo, esperado) => {
      const { ctx, painel } = contexto();
      await assentar();
      painel.rolarAte(topo);
      const parar = observar(ctx);
      mudar(ctx.currentChat.messages);
      painel.crescer(200);
      await assentar();
      parar();

      expect(painel.scrollTop).toBe(esperado);
      expect(ctx.makeMessagesRead).not.toHaveBeenCalled();
    });

    const naFaixa = (ctx, painel, deslocamento) => {
      const faixa = document.createElement('li');
      Object.defineProperty(faixa, 'offsetTop', { value: deslocamento });
      painel.appendChild(faixa);
      ctx.irParaAFaixa(faixa);
    };

    it('aberta na faixa e já no fim, continua no fim, e a foto que carrega ainda respeita a faixa', async () => {
      const { ctx, painel } = contexto({ $nextTick: nextTick });
      await assentar();
      naFaixa(ctx, painel, 800);
      const parar = observar(ctx);
      entrar(ctx.currentChat.messages);
      painel.naProximaTela(200);
      await assentar();
      parar();
      expect(painel.scrollTop).toBe(800);

      painel.crescer(900);
      painel.carregar();
      expect(painel.scrollTop).toBe(744);
    });

    it('aberta na faixa, com não lidas abaixo da tela, fica na faixa', async () => {
      const { ctx, painel } = contexto({ $nextTick: nextTick });
      await assentar();
      naFaixa(ctx, painel, 300);
      const parar = observar(ctx);
      entrar(ctx.currentChat.messages);
      painel.naProximaTela(200);
      await assentar();
      parar();

      expect(painel.scrollTop).toBe(244);
    });

    it('não tira a conversa da mensagem do link, que foi pedida na mesma hora', async () => {
      const { ctx, painel } = contexto();
      await assentar();
      const alvo = document.createElement('li');
      alvo.id = 'message1';
      alvo.scrollIntoView = () => painel.rolarAte(300);
      painel.appendChild(alvo);
      const parar = observar(ctx);
      entrar(ctx.currentChat.messages);
      ctx.onScrollToMessage({ messageId: 1 });
      await assentar();
      parar();

      expect(painel.scrollTop).toBe(300);
    });
  });

  it('aberta na faixa de não lidas, a foto que carrega deixa a faixa no alto da tela', async () => {
    const { ctx, painel } = contexto({
      pele: 'whatsapp',
      currentChat: {
        id: 9,
        dataFetched: true,
        agent_last_seen_at: 5,
        messages: [
          { id: 1, created_at: 1, message_type: 0, content_attributes: {} },
          { id: 2, created_at: 9, message_type: 0, content_attributes: {} },
        ],
      },
    });
    await assentar();
    const faixa = document.createElement('li');
    faixa.setAttribute('data-faixa-nao-lidas', '');
    Object.defineProperty(faixa, 'offsetTop', { value: 800 });
    painel.appendChild(faixa);
    await ctx.abrirNaPele(true);
    painel.dispatchEvent(new Event('scroll'));
    // Com a foto ainda sem altura, a faixa não cabe no alto da tela.
    expect(painel.scrollTop).toBe(600);
    painel.crescer(900);
    painel.carregar();
    expect(painel.scrollTop).toBe(744);

    // Depois que a pessoa rola, ninguém mexe mais.
    painel.dispatchEvent(new Event('wheel'));
    painel.rolarAte(500);
    painel.carregar();
    expect(painel.scrollTop).toBe(500);
  });

  it.each(['whatsapp', null])(
    'a mensagem do link não sai da tela quando as fotos depois dela carregam (pele: %s)',
    async pele => {
      const { ctx, painel } = contexto({ pele });
      await assentar();
      const alvo = document.createElement('li');
      alvo.id = 'message1';
      alvo.scrollIntoView = () => painel.rolarAte(580);
      painel.appendChild(alvo);
      if (pele) await ctx.irParaCitada(1);
      else ctx.onScrollToMessage({ messageId: 1 });
      await assentar();
      painel.rolarAte(600);
      painel.crescer(900);
      painel.carregar();

      expect(painel.scrollTop).toBe(600);
    }
  );

  it('no e-mail novo, com o mais recente no topo, não mexe', async () => {
    const { painel } = contexto({ emailNovo: true });
    await assentar();
    painel.crescer(330);
    painel.carregar();

    expect(painel.scrollTop).toBe(0);
  });
});
