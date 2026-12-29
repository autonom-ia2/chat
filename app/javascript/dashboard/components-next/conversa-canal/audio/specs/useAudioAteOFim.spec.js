import { defineComponent, h, nextTick, ref, useTemplateRef } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import { useAudioAteOFim } from '../useAudioAteOFim';

// #4257. O jsdom não toca áudio: aqui o <audio> é de mentira e repete, na ordem, o que o Chrome e o Safari do iPhone
// fizeram com um arquivo servido por link com prazo.
const ARQUIVO = 'https://x.test/rails/active_storage/longo.ogg';

const montar = () => {
  const dataUrl = ref(ARQUIVO);
  let audio;
  const wrapper = mount(
    defineComponent({
      setup() {
        const player = useTemplateRef('player');
        audio = useAudioAteOFim(player, () => dataUrl.value);
        return () =>
          h('audio', {
            ref: 'player',
            src: audio.endereco.value,
            ...Object.fromEntries(
              Object.entries(audio.eventos).map(([nome, aoOcorrer]) => [
                `on${nome[0].toUpperCase()}${nome.slice(1)}`,
                aoOcorrer,
              ])
            ),
          });
      },
    })
  );
  const el = wrapper.get('audio').element;
  const estado = {
    paused: true,
    ended: false,
    error: null,
    duration: 600,
    currentTime: 0,
    playbackRate: 1,
  };
  Object.keys(estado).forEach(nome =>
    Object.defineProperty(el, nome, {
      get: () => estado[nome],
      set: valor => {
        estado[nome] = valor;
      },
    })
  );
  const avisar = nome => el.dispatchEvent(new Event(nome));
  el.play = vi.fn(async () => {
    estado.paused = false;
    estado.ended = false;
    avisar('play');
  });
  el.pause = vi.fn(() => {
    estado.paused = true;
    avisar('pause');
  });
  // O navegador zera tudo ao receber outro `src`.
  const carregar = () => {
    Object.assign(estado, {
      ended: false,
      error: null,
      currentTime: 0,
      playbackRate: 1,
    });
    avisar('timeupdate');
    avisar('loadedmetadata');
  };
  const andarAte = segundos => {
    estado.currentTime = segundos;
    avisar('timeupdate');
  };
  // Entre um evento e outro o navegador esvazia as promessas pendentes.
  // O Chrome avisa o erro com o áudio ainda "tocando" e só depois pausa sozinho, se ninguém deu play de novo.
  const falharNoChrome = async () => {
    const plays = el.play.mock.calls.length;
    estado.error = { code: 2 };
    avisar('error');
    await flushPromises();
    if (el.play.mock.calls.length === plays) estado.paused = true;
    avisar('pause');
  };
  const falharNoIphone = async () => {
    Object.assign(estado, { paused: true, ended: true });
    avisar('pause');
    await flushPromises();
    avisar('ended');
    await flushPromises();
  };
  return {
    audio,
    wrapper,
    dataUrl,
    el,
    estado,
    avisar,
    carregar,
    andarAte,
    falharNoChrome,
    falharNoIphone,
  };
};

describe('useAudioAteOFim', () => {
  let agora;
  beforeEach(() => {
    agora = 1000;
    vi.spyOn(Date, 'now').mockImplementation(() => {
      agora += 1;
      return agora;
    });
    // O servidor responde: quem falhou foi o arquivo, não a rede.
    vi.stubGlobal('fetch', vi.fn().mockResolvedValue({ type: 'opaque' }));
  });
  afterEach(() => {
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it.each(['falharNoChrome', 'falharNoIphone'])(
    'link vencido no meio (%s): endereço novo, mesmo ponto, mesma velocidade, tocando',
    async falhar => {
      const t = montar();
      t.carregar();
      t.audio.mudarVelocidade(1.5);
      await t.audio.tocar();
      t.andarAte(301);
      const vencido = t.el.src;

      await t[falhar]();
      expect(t.audio.tocando.value).toBe(true);
      await nextTick();
      expect(t.el.src).not.toBe(vencido);
      expect(t.el.play).toHaveBeenCalledTimes(2);

      t.carregar();
      expect(t.estado.currentTime).toBe(301);
      expect(t.estado.playbackRate).toBe(1.5);
      expect(t.audio.atual.value).toBe(301);
      expect(t.audio.tocando.value).toBe(true);
    }
  );

  it('vence de novo mais adiante: segue de novo', async () => {
    const t = montar();
    t.carregar();
    await t.audio.tocar();
    t.andarAte(300);
    await t.falharNoChrome();
    await nextTick();
    t.carregar();
    t.andarAte(590);
    await t.falharNoChrome();
    await nextTick();
    expect(t.el.play).toHaveBeenCalledTimes(3);
    expect(t.audio.tocando.value).toBe(true);
  });

  it('o link novo também falha: para no ponto, e o play seguinte tenta dali', async () => {
    const t = montar();
    t.carregar();
    await t.audio.tocar();
    t.andarAte(120);
    await t.falharNoChrome();
    await t.falharNoChrome();
    await t.falharNoChrome();

    expect(t.audio.tocando.value).toBe(false);
    expect(t.audio.atual.value).toBe(120);

    await t.audio.tocar();
    t.carregar();
    expect(t.estado.currentTime).toBe(120);
    expect(t.audio.tocando.value).toBe(true);
  });

  it('arquivo quebrado num ponto: não fica pedindo link para sempre', async () => {
    const t = montar();
    t.carregar();
    await t.audio.tocar();
    t.andarAte(50);
    await t.falharNoChrome();
    await nextTick();
    t.carregar();
    await t.falharNoChrome();
    t.carregar();
    await t.falharNoChrome();
    expect(t.el.play).toHaveBeenCalledTimes(3);
    expect(t.audio.tocando.value).toBe(false);
  });

  it('acabou de verdade: volta ao começo sem pedir link', async () => {
    const t = montar();
    t.carregar();
    const endereco = t.el.src;
    await t.audio.tocar();
    t.andarAte(600);
    await t.falharNoIphone();
    await nextTick();
    expect(t.audio.tocando.value).toBe(false);
    expect(t.audio.atual.value).toBe(0);
    expect(t.el.src).toBe(endereco);
  });

  it('para a menos de um segundo do fim: busca o que falta', async () => {
    const t = montar();
    t.estado.duration = 3;
    t.carregar();
    await t.audio.tocar();
    t.andarAte(2.2);
    await t.falharNoIphone();
    t.carregar();
    expect(t.estado.currentTime).toBe(2.2);
    expect(t.audio.tocando.value).toBe(true);
  });

  it('voltou a um trecho onde já tinha parado: o link vencido de novo é trocado', async () => {
    const t = montar();
    t.carregar();
    await t.audio.tocar();
    t.andarAte(300);
    await t.falharNoChrome();
    t.carregar();
    t.andarAte(302);
    t.audio.irPara(300);
    await t.falharNoChrome();
    expect(t.el.play).toHaveBeenCalledTimes(3);
    expect(t.audio.tocando.value).toBe(true);
  });

  it('a pessoa pausa enquanto o link novo chega: continua pausado, no ponto', async () => {
    const t = montar();
    t.carregar();
    await t.audio.tocar();
    t.andarAte(200);
    await t.falharNoChrome();
    t.audio.pausar();
    t.carregar();
    expect(t.audio.tocando.value).toBe(false);
    expect(t.estado.currentTime).toBe(200);
  });

  it('falha sem ninguém ouvindo: não pede nada; o play pede o link novo', async () => {
    const t = montar();
    const endereco = t.el.src;
    await t.falharNoChrome();
    await nextTick();
    expect(t.el.src).toBe(endereco);
    await t.audio.tocar();
    expect(t.el.src).not.toBe(endereco);
    expect(t.audio.tocando.value).toBe(true);
  });

  it('o endereço do anexo muda enquanto toca: segue do mesmo ponto', async () => {
    const t = montar();
    t.carregar();
    await t.audio.tocar();
    t.andarAte(30);
    t.dataUrl.value = 'https://x.test/rails/active_storage/convertido.ogg';
    await nextTick();
    await nextTick();
    expect(t.el.src).toContain('convertido.ogg');
    t.carregar();
    expect(t.estado.currentTime).toBe(30);
    expect(t.audio.tocando.value).toBe(true);
  });

  describe('empacou sem avisar (pulo para a frente no iPhone)', () => {
    const LINK_VELHO = 5 * 60 * 1000;
    beforeEach(() =>
      vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] })
    );
    afterEach(() => vi.useRealTimers());

    it('link velho: pede outro e segue do ponto escolhido', async () => {
      const t = montar();
      t.carregar();
      const vencido = t.el.src;
      await t.audio.tocar();
      agora += LINK_VELHO;
      t.audio.irPara(400);
      await vi.advanceTimersByTimeAsync(3000);
      expect(t.el.src).not.toBe(vencido);
      t.carregar();
      expect(t.estado.currentTime).toBe(400);
      expect(t.audio.tocando.value).toBe(true);
      // Continua parado no mesmo ponto: é a rede, espera sem pedir de novo.
      const novo = t.el.src;
      await vi.advanceTimersByTimeAsync(10000);
      expect(t.el.src).toBe(novo);
    });

    it('link novo ou áudio pausado: não mexe', async () => {
      const t = montar();
      t.carregar();
      const endereco = t.el.src;
      await t.audio.tocar();
      await vi.advanceTimersByTimeAsync(5000);
      expect(t.el.src).toBe(endereco);

      t.audio.pausar();
      agora += LINK_VELHO;
      t.audio.irPara(400);
      await vi.advanceTimersByTimeAsync(5000);
      expect(t.el.src).toBe(endereco);
    });
  });

  describe('a rede cai no meio do áudio', () => {
    beforeEach(() =>
      vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] })
    );
    afterEach(() => vi.useRealTimers());

    const semRede = () => fetch.mockRejectedValue(new TypeError('sem rede'));
    const redeVoltou = () => fetch.mockResolvedValue({ type: 'opaque' });
    const passar = async ms => {
      agora += ms;
      await vi.advanceTimersByTimeAsync(ms);
    };
    // O link novo também falha, e o navegador ainda avisa que o tempo foi a zero.
    const cair = async t => {
      await t.falharNoChrome();
      t.estado.currentTime = 0;
      await t.falharNoChrome();
      t.avisar('timeupdate');
      await flushPromises();
    };
    // O Safari recusa o play antes de avisar o erro, e o áudio não aparece como pausado.
    const cairNoIphone = async t => {
      const tocarDeVerdade = t.el.play;
      t.el.play = vi.fn(async () => {
        Object.assign(t.estado, {
          paused: false,
          ended: false,
          currentTime: 0,
          error: { code: 4 },
        });
        throw new DOMException('', 'NotSupportedError');
      });
      await t.falharNoIphone();
      t.avisar('error');
      await flushPromises();
      t.el.play = tocarDeVerdade;
    };
    const ouvindoAte = async segundos => {
      const t = montar();
      t.carregar();
      await t.audio.tocar();
      t.andarAte(segundos);
      return t;
    };

    it('a rede volta: segue sozinho do mesmo ponto', async () => {
      const t = await ouvindoAte(120);
      semRede();
      await cair(t);
      await passar(20000);
      expect(t.audio.tocando.value).toBe(true);
      expect(t.audio.atual.value).toBe(120);

      const parado = t.el.src;
      redeVoltou();
      await passar(3000);
      expect(t.el.src).not.toBe(parado);
      t.carregar();
      expect(t.estado.currentTime).toBe(120);
      expect(t.estado.paused).toBe(false);
      expect(t.audio.tocando.value).toBe(true);
    });

    it('no iPhone, a recusa do play chega antes do erro: espera a rede do mesmo jeito', async () => {
      const t = await ouvindoAte(120);
      semRede();
      await cairNoIphone(t);
      expect(t.audio.tocando.value).toBe(true);
      expect(fetch).toHaveBeenCalledTimes(1);

      redeVoltou();
      await passar(3000);
      t.carregar();
      expect(t.estado.currentTime).toBe(120);
      expect(t.audio.tocando.value).toBe(true);
    });

    // O sinal some sem cortar nada: o pedido fica pendurado até alguém desistir dele.
    const sinalMudo = () =>
      fetch.mockImplementation(
        (_url, { signal }) =>
          new Promise((_, recusar) => {
            signal.addEventListener('abort', () => recusar(signal.reason));
          })
      );

    it('sinal mudo com o link ainda novo: a rede volta e ele segue', async () => {
      const t = await ouvindoAte(120);
      const parado = t.el.src;
      sinalMudo();
      await passar(3000);
      await passar(10000);
      expect(t.el.src).toBe(parado);
      redeVoltou();
      await passar(3000);
      expect(t.el.src).not.toBe(parado);
      t.carregar();
      expect(t.estado.currentTime).toBe(120);
      expect(t.audio.tocando.value).toBe(true);
    });

    it('a rede só está lenta: espera sem recomeçar o download', async () => {
      const t = await ouvindoAte(120);
      const endereco = t.el.src;
      await passar(3000);
      await passar(3000);
      await passar(3000);
      expect(t.el.src).toBe(endereco);
      expect(t.audio.tocando.value).toBe(true);
    });

    it('rede lenta quando o link completa um minuto: também não recomeça', async () => {
      const t = await ouvindoAte(120);
      const endereco = t.el.src;
      agora += 54000;
      await passar(3000);
      await passar(3000);
      await passar(3000);
      expect(t.el.src).toBe(endereco);
      expect(t.audio.tocando.value).toBe(true);
    });

    it('carregou durante a pergunta e o sinal sumiu de novo: a rede volta e ele segue', async () => {
      const t = montar();
      sinalMudo();
      await t.audio.tocar();
      await passar(3000);
      t.carregar();
      await passar(3000);
      await passar(10000);
      const parado = t.el.src;
      redeVoltou();
      await passar(3000);
      expect(t.el.src).not.toBe(parado);
      expect(t.audio.tocando.value).toBe(true);
    });

    it('voltou a andar sozinho durante a espera: não troca o endereço', async () => {
      const t = await ouvindoAte(120);
      const endereco = t.el.src;
      sinalMudo();
      await passar(3000);
      await passar(10000);
      redeVoltou();
      t.andarAte(122);
      await passar(2900);
      t.andarAte(124);
      await passar(2900);
      expect(t.el.src).toBe(endereco);
    });

    it('a carga falha enquanto pergunta pela rede: espera e segue', async () => {
      const t = await ouvindoAte(120);
      sinalMudo();
      await passar(3000);
      semRede();
      await cair(t);
      expect(t.audio.tocando.value).toBe(true);
      redeVoltou();
      await passar(3000);
      t.carregar();
      expect(t.estado.currentTime).toBe(120);
      expect(t.audio.tocando.value).toBe(true);
    });

    it('um minuto parado no mesmo ponto, mesmo com link novo: para de verdade', async () => {
      const t = await ouvindoAte(120);
      for (let i = 0; i < 60; i += 1) {
        // eslint-disable-next-line no-await-in-loop
        await passar(3000);
      }
      expect(t.audio.tocando.value).toBe(false);
      expect(t.estado.paused).toBe(true);
      expect(t.audio.atual.value).toBe(120);
    });

    it('a pessoa pula para outro ponto durante a espera: o minuto recomeça, e segue dali', async () => {
      const t = await ouvindoAte(120);
      semRede();
      await cair(t);
      await passar(55000);
      t.audio.irPara(300);
      await passar(30000);
      expect(t.audio.tocando.value).toBe(true);
      redeVoltou();
      await passar(3000);
      t.carregar();
      expect(t.estado.currentTime).toBe(300);
      expect(t.audio.tocando.value).toBe(true);
    });

    it('pedido pendurado, sem resposta nem erro: tenta de novo', async () => {
      const t = await ouvindoAte(120);
      sinalMudo();
      await cair(t);
      const parado = t.el.src;
      await passar(10000);
      redeVoltou();
      await passar(3000);
      expect(t.el.src).not.toBe(parado);
      expect(t.audio.tocando.value).toBe(true);
    });

    it('trocou de rede: a carga falhou, mas o servidor já responde; segue sozinho', async () => {
      const t = await ouvindoAte(120);
      await cair(t);
      t.carregar();
      expect(t.estado.currentTime).toBe(120);
      expect(t.estado.paused).toBe(false);
      expect(t.audio.tocando.value).toBe(true);
    });

    it('o servidor responde e o arquivo não toca: para na hora, no ponto', async () => {
      const t = await ouvindoAte(120);
      await cair(t);
      await t.falharNoChrome();
      expect(t.audio.tocando.value).toBe(false);
      expect(t.audio.atual.value).toBe(120);

      const parado = t.el.src;
      await passar(60000);
      expect(t.el.src).toBe(parado);
      expect(fetch).toHaveBeenCalledTimes(2);
    });

    it('a rede volta e o arquivo não toca: para', async () => {
      const t = await ouvindoAte(120);
      semRede();
      await cair(t);
      redeVoltou();
      await passar(3000);
      await t.falharNoChrome();
      expect(t.audio.tocando.value).toBe(false);
      expect(t.audio.atual.value).toBe(120);
    });

    it('a pessoa pausa durante a espera: não volta sozinho, e o play segue do ponto', async () => {
      const t = await ouvindoAte(120);
      semRede();
      await cair(t);
      t.audio.pausar();
      const parado = t.el.src;
      redeVoltou();
      await passar(20000);
      expect(t.el.src).toBe(parado);
      expect(t.audio.tocando.value).toBe(false);

      await t.audio.tocar();
      t.carregar();
      expect(t.estado.currentTime).toBe(120);
      expect(t.audio.tocando.value).toBe(true);
    });

    it('pausa pelo fone durante a espera: também vale', async () => {
      const t = await ouvindoAte(120);
      semRede();
      await cairNoIphone(t);
      await passar(3000);
      t.el.pause();
      expect(t.audio.tocando.value).toBe(false);
      const parado = t.el.src;
      redeVoltou();
      await passar(20000);
      expect(t.el.src).toBe(parado);
    });

    it('pausa pelo fone com a primeira pergunta ainda no ar: também vale', async () => {
      const t = await ouvindoAte(120);
      fetch.mockReturnValue(new Promise(() => {}));
      await cairNoIphone(t);
      t.el.pause();
      expect(t.audio.tocando.value).toBe(false);
    });

    it('pausa e play pelo fone, minutos depois e ainda sem sinal: o minuto recomeça', async () => {
      const t = await ouvindoAte(120);
      sinalMudo();
      await passar(3000);
      await passar(10000);
      t.el.pause();
      await passar(120000);
      await t.el.play();
      t.avisar('play');
      await passar(3000);
      await passar(10000);
      expect(t.audio.tocando.value).toBe(true);
      redeVoltou();
      await passar(3000);
      t.carregar();
      expect(t.estado.currentTime).toBe(120);
      expect(t.audio.tocando.value).toBe(true);
    });

    it('caiu de novo logo depois de voltar, no iPhone: espera no ponto, não volta ao começo', async () => {
      const t = await ouvindoAte(120);
      await t.falharNoIphone();
      t.carregar();
      t.andarAte(120.5);
      semRede();
      await t.falharNoIphone();
      expect(t.audio.tocando.value).toBe(true);
      expect(t.audio.atual.value).toBe(120.5);

      redeVoltou();
      await passar(3000);
      t.carregar();
      expect(t.estado.currentTime).toBe(120.5);
      expect(t.audio.tocando.value).toBe(true);
    });

    it('caiu de novo no iPhone e a pessoa pausou: o play segue do ponto', async () => {
      const t = await ouvindoAte(120);
      await t.falharNoIphone();
      t.carregar();
      t.andarAte(120.5);
      semRede();
      await t.falharNoIphone();
      t.audio.pausar();
      await t.audio.tocar();
      t.carregar();
      expect(t.estado.currentTime).toBe(120.5);
    });

    it('painel ocupado: a pausa do próprio Chrome chega atrasada e não cancela a espera', async () => {
      const t = await ouvindoAte(120);
      semRede();
      await t.falharNoChrome();
      t.avisar('error');
      await passar(400);
      t.el.pause();
      expect(t.audio.tocando.value).toBe(true);
    });

    it('a rede vai e volta sem o áudio andar: o minuto é um só', async () => {
      const t = await ouvindoAte(120);
      semRede();
      await cair(t);
      await passar(39000);
      redeVoltou();
      await passar(3000);
      semRede();
      await t.falharNoChrome();
      await passar(15000);
      expect(t.audio.tocando.value).toBe(true);
      await passar(9000);
      expect(t.audio.tocando.value).toBe(false);
      expect(t.audio.atual.value).toBe(120);
    });

    it('a aba dormiu durante a espera: não volta a tocar minutos depois', async () => {
      const t = await ouvindoAte(120);
      semRede();
      await cair(t);
      const parado = t.el.src;
      agora += 5 * 60 * 1000;
      redeVoltou();
      await passar(3000);
      expect(t.el.src).toBe(parado);
      expect(t.audio.tocando.value).toBe(false);
      expect(t.audio.atual.value).toBe(120);
    });

    it('troca de conversa: cancela a espera', async () => {
      const t = await ouvindoAte(120);
      semRede();
      await cair(t);
      const parado = t.audio.endereco.value;
      expect(fetch).toHaveBeenCalledTimes(1);
      t.wrapper.unmount();
      fetch.mockClear();
      redeVoltou();
      await passar(20000);
      expect(fetch).not.toHaveBeenCalled();
      expect(t.audio.endereco.value).toBe(parado);
    });

    it('a rede não volta em um minuto: para, no ponto', async () => {
      const t = await ouvindoAte(120);
      semRede();
      await cair(t);
      await passar(57000);
      expect(t.audio.tocando.value).toBe(true);
      await passar(6000);
      expect(t.audio.tocando.value).toBe(false);
      expect(t.audio.atual.value).toBe(120);
      fetch.mockClear();
      await passar(20000);
      expect(fetch).not.toHaveBeenCalled();
    });
  });

  it('play antes de carregar e a carga falha: a recusa do play antigo não cancela a retomada', async () => {
    const t = montar();
    const tocarDeVerdade = t.el.play;
    let recusar;
    t.el.play = vi.fn(
      () =>
        new Promise((_, reject) => {
          recusar = reject;
        })
    );
    t.audio.tocar();
    t.el.play = tocarDeVerdade;
    recusar(new DOMException('', 'NotSupportedError'));
    await t.falharNoChrome();
    await flushPromises();
    expect(tocarDeVerdade).toHaveBeenCalledTimes(1);
    t.carregar();
    expect(t.audio.tocando.value).toBe(true);
  });

  it('a falha chega antes do evento `play`: retoma na hora', async () => {
    const t = montar();
    t.carregar();
    const vencido = t.el.src;
    t.el.play = vi.fn(() => new Promise(() => {}));
    t.audio.tocar();
    await t.falharNoChrome();
    await nextTick();
    expect(t.el.src).not.toBe(vencido);
    expect(t.el.play).toHaveBeenCalledTimes(2);
  });

  it('pausado pelo fone durante a retomada: o botão mostra pausado', async () => {
    const t = montar();
    t.carregar();
    await t.audio.tocar();
    t.andarAte(200);
    await t.falharNoChrome();
    await nextTick();
    t.el.pause();
    // Sem esperar carregar: a rede pode estar parada, e o próximo toque é para voltar a ouvir.
    expect(t.audio.tocando.value).toBe(false);
    t.carregar();
    expect(t.audio.tocando.value).toBe(false);
    expect(t.estado.currentTime).toBe(200);
  });

  it('falha enquanto mede a duração: retoma do começo, não do fim', async () => {
    const t = montar();
    t.estado.duration = Infinity;
    t.carregar();
    await t.audio.tocar();
    await t.falharNoChrome();
    expect(t.audio.atual.value).toBe(0);
  });

  it('gravado no navegador, sem duração: mede e volta ao ponto', () => {
    const t = montar();
    t.estado.duration = Infinity;
    t.carregar();
    expect(t.estado.currentTime).toBe(Number.MAX_SAFE_INTEGER);
    t.estado.duration = 42;
    t.avisar('timeupdate');
    expect(t.audio.duracao.value).toBe(42);
    expect(t.estado.currentTime).toBe(0);
  });

  it('o navegador recusa o play: o botão volta para "tocar"', async () => {
    const t = montar();
    t.carregar();
    t.el.play = vi
      .fn()
      .mockRejectedValue(new DOMException('', 'NotAllowedError'));
    await t.audio.tocar();
    expect(t.audio.tocando.value).toBe(false);
  });
});
