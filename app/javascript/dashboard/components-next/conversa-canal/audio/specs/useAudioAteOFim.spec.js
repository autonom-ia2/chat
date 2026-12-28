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
  const falharNoChrome = () => {
    Object.assign(estado, { paused: true, error: { code: 2 } });
    avisar('error');
    avisar('pause');
  };
  const falharNoIphone = () => {
    Object.assign(estado, { paused: true, ended: true });
    avisar('pause');
    avisar('ended');
  };
  return {
    audio,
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
  });
  afterEach(() => vi.restoreAllMocks());

  it.each(['falharNoChrome', 'falharNoIphone'])(
    'link vencido no meio (%s): endereço novo, mesmo ponto, mesma velocidade, tocando',
    async falhar => {
      const t = montar();
      t.carregar();
      t.audio.mudarVelocidade(1.5);
      await t.audio.tocar();
      t.andarAte(301);
      const vencido = t.el.src;

      t[falhar]();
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
    t.falharNoChrome();
    await nextTick();
    t.carregar();
    t.andarAte(590);
    t.falharNoChrome();
    await nextTick();
    expect(t.el.play).toHaveBeenCalledTimes(3);
    expect(t.audio.tocando.value).toBe(true);
  });

  it('o link novo também falha: para no ponto, e o play seguinte tenta dali', async () => {
    const t = montar();
    t.carregar();
    await t.audio.tocar();
    t.andarAte(120);
    t.falharNoChrome();
    await nextTick();
    t.falharNoChrome();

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
    t.falharNoChrome();
    await nextTick();
    t.carregar();
    t.falharNoChrome();
    await nextTick();
    expect(t.el.play).toHaveBeenCalledTimes(2);
    expect(t.audio.tocando.value).toBe(false);
  });

  it('acabou de verdade: volta ao começo sem pedir link', async () => {
    const t = montar();
    t.carregar();
    const endereco = t.el.src;
    await t.audio.tocar();
    t.andarAte(600);
    t.falharNoIphone();
    await nextTick();
    expect(t.audio.tocando.value).toBe(false);
    expect(t.audio.atual.value).toBe(0);
    expect(t.el.src).toBe(endereco);
  });

  it('a pessoa pausa enquanto o link novo chega: continua pausado, no ponto', async () => {
    const t = montar();
    t.carregar();
    await t.audio.tocar();
    t.andarAte(200);
    t.falharNoChrome();
    t.audio.pausar();
    await nextTick();
    t.carregar();
    expect(t.el.play).toHaveBeenCalledTimes(1);
    expect(t.audio.tocando.value).toBe(false);
    expect(t.estado.currentTime).toBe(200);
  });

  it('falha sem ninguém ouvindo: não pede nada; o play pede o link novo', async () => {
    const t = montar();
    const endereco = t.el.src;
    t.falharNoChrome();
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
    t.falharNoChrome();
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
    t.falharNoChrome();
    await nextTick();
    expect(t.el.src).not.toBe(vencido);
    expect(t.el.play).toHaveBeenCalledTimes(2);
  });

  it('pausado pelo fone durante a retomada: o botão mostra pausado', async () => {
    const t = montar();
    t.carregar();
    await t.audio.tocar();
    t.andarAte(200);
    t.falharNoChrome();
    await nextTick();
    t.el.pause();
    t.carregar();
    expect(t.audio.tocando.value).toBe(false);
    expect(t.estado.currentTime).toBe(200);
  });

  it('falha enquanto mede a duração: retoma do começo, não do fim', async () => {
    const t = montar();
    t.estado.duration = Infinity;
    t.carregar();
    await t.audio.tocar();
    t.falharNoChrome();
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
