import { mount, flushPromises } from '@vue/test-utils';
import AudioRecorder from '../AudioRecorder.vue';

// O gravador falso guarda os ouvintes para o teste disparar o fim da gravação.
const ouvintes = {};
let carregar;
let gravando = true;
let converter = blob => Promise.resolve(blob);
vi.mock('wavesurfer.js', () => ({
  default: {
    create: () => ({
      plugins: [
        {
          on: (evento, fn) => {
            ouvintes[evento] = fn;
          },
          startRecording: () => Promise.resolve(),
          stopRecording: vi.fn(),
          isRecording: () => gravando,
          isPaused: () => false,
          stopMic: vi.fn(),
        },
      ],
      on: vi.fn(),
      load: (...args) => carregar(...args),
      destroy: vi.fn(),
    }),
  },
}));
vi.mock('wavesurfer.js/dist/plugins/record.js', () => ({
  default: { create: () => ({}) },
}));
vi.mock('../utils/audioConversionUtils', () => ({
  convertAudio: blob => converter(blob),
}));

const abortado = () =>
  new DOMException('signal is aborted without reason', 'AbortError');

describe('AudioRecorder', () => {
  beforeAll(() => {
    globalThis.MediaRecorder = { isTypeSupported: () => true };
    URL.createObjectURL = () => 'blob:audio';
    URL.revokeObjectURL = () => {};
  });

  // #1702: a seta do WhatsApp para e envia; o gravador fecha antes da prévia carregar.
  it('fechar durante o carregamento da prévia não deixa erro solto', async () => {
    const soltos = [];
    const pegar = motivo => soltos.push(motivo);
    process.on('unhandledRejection', pegar);
    let rejeitar;
    carregar = () =>
      new Promise((_, r) => {
        rejeitar = r;
      });

    const wrapper = mount(AudioRecorder, {
      props: { audioRecordFormat: 'audio/ogg' },
    });
    await ouvintes['record-end'](new Blob(['x'], { type: 'audio/ogg' }));
    expect(wrapper.emitted('finishRecord')).toHaveLength(1);

    wrapper.unmount();
    rejeitar(abortado());
    await flushPromises();
    await new Promise(r => {
      setTimeout(r, 0);
    });
    process.off('unhandledRejection', pegar);

    expect(soltos).toEqual([]);
  });

  it('falha do carregamento com o gravador aberto continua aparecendo', async () => {
    const falha = new Error('arquivo ruim');
    carregar = () => Promise.reject(falha);
    const soltos = [];
    const pegar = motivo => soltos.push(motivo);
    process.on('unhandledRejection', pegar);

    const wrapper = mount(AudioRecorder, {
      props: { audioRecordFormat: 'audio/ogg' },
    });
    await ouvintes['record-end'](new Blob(['x'], { type: 'audio/ogg' }));
    await flushPromises();
    await new Promise(r => {
      setTimeout(r, 0);
    });
    process.off('unhandledRejection', pegar);
    wrapper.unmount();

    expect(soltos).toEqual([falha]);
  });

  // #3367: a pessoa apertou a seta e saiu da conversa antes de o áudio ficar pronto.
  describe('fechar depois do pedido de envio', () => {
    const AUDIO = new Blob(['x'], { type: 'audio/ogg' });
    const montar = () =>
      mount(AudioRecorder, { props: { audioRecordFormat: 'audio/ogg' } });
    beforeEach(() => {
      gravando = true;
      converter = blob => Promise.resolve(blob);
      carregar = vi.fn(() => Promise.resolve());
    });

    it('entrega o áudio a quem pediu, uma vez, sem montar a prévia', async () => {
      const wrapper = montar();
      const aoSair = vi.fn();
      wrapper.vm.stopRecording(aoSair);
      wrapper.unmount();
      await ouvintes['record-end'](AUDIO);
      expect(aoSair).toHaveBeenCalledTimes(1);
      expect(aoSair.mock.calls[0][0]).toMatchObject({
        type: 'audio/ogg',
        size: 1,
        file: expect.any(File),
      });
      expect(carregar).not.toHaveBeenCalled();
      expect(wrapper.emitted('finishRecord')).toBeUndefined();
    });

    it('fecha no meio da conversão: também entrega', async () => {
      let converteu;
      converter = () =>
        new Promise(resolve => {
          converteu = resolve;
        });
      const wrapper = montar();
      const aoSair = vi.fn();
      wrapper.vm.stopRecording(aoSair);
      const fim = ouvintes['record-end'](AUDIO);
      wrapper.unmount();
      converteu(AUDIO);
      await fim;
      expect(aoSair).toHaveBeenCalledTimes(1);
    });

    it('a gravação parou sozinha, e o pedido veio no meio da conversão: entrega', async () => {
      let converteu;
      converter = () =>
        new Promise(resolve => {
          converteu = resolve;
        });
      const wrapper = montar();
      gravando = false;
      const fim = ouvintes['record-end'](AUDIO);
      const aoSair = vi.fn();
      wrapper.vm.stopRecording(aoSair);
      wrapper.unmount();
      converteu(AUDIO);
      await fim;
      expect(aoSair).toHaveBeenCalledTimes(1);
    });

    it('a conversão falha: avisa quem pediu, sem áudio', async () => {
      converter = () => Promise.reject(new Error('x'));
      const wrapper = montar();
      const aoSair = vi.fn();
      wrapper.vm.stopRecording(aoSair);
      wrapper.unmount();
      await ouvintes['record-end'](AUDIO);
      expect(aoSair.mock.calls).toEqual([[]]);
    });

    it('com o gravador aberto, segue pelo evento de sempre', async () => {
      const wrapper = montar();
      const aoSair = vi.fn();
      wrapper.vm.stopRecording(aoSair);
      await ouvintes['record-end'](AUDIO);
      expect(wrapper.emitted('finishRecord')).toHaveLength(1);
      expect(aoSair).not.toHaveBeenCalled();
    });

    it('sem o pedido, ou sem nada gravado, fechar descarta', async () => {
      converter = vi.fn(blob => Promise.resolve(blob));
      montar().unmount();
      await ouvintes['record-end'](AUDIO);

      gravando = false;
      const wrapper = montar();
      const aoSair = vi.fn();
      wrapper.vm.stopRecording(aoSair);
      wrapper.unmount();
      await ouvintes['record-end'](AUDIO);
      expect(aoSair).not.toHaveBeenCalled();
      expect(converter).not.toHaveBeenCalled();
    });
  });
});
