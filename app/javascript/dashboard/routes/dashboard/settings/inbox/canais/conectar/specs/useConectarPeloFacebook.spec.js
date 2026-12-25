import { defineComponent, h, reactive } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import { useConectarPeloFacebook } from '../useConectarPeloFacebook';
import { criarLoja, global } from './apoio';

// #4087 — o que só os Primeiros passos com o Guia pedem: continuar olhando a lista depois de "vamos tentar de novo".
// O resto está em ConectarPeloFacebook.spec.js.
const { rodar } = vi.hoisted(() => ({ rodar: vi.fn() }));
vi.mock('dashboard/composables/useWhatsappEmbeddedSignup', () => ({
  SIGNUP_TIMEOUT_CODE: 'WHATSAPP_SIGNUP_TIMEOUT',
  useWhatsappEmbeddedSignup: () => ({
    runEmbeddedSignup: rodar,
    reopenEmbeddedSignup: vi.fn(),
  }),
}));
vi.mock('../../../channels/whatsapp/utils', () => ({
  setupFacebookSdk: vi.fn().mockResolvedValue(),
}));

const OFICIAL = { id: 50, channel_type: 'Channel::Whatsapp' };
const estado = reactive({ caixas: [] });

describe('useConectarPeloFacebook', () => {
  let facebook;
  let aoConectar;
  let buscar;
  let wrapper;

  const abrir = async (opcoes = {}) => {
    wrapper = mount(
      defineComponent({
        setup() {
          facebook = useConectarPeloFacebook({ aoConectar, ...opcoes });
          return () => h('div');
        },
      }),
      {
        global: global(
          criarLoja(estado, {
            'inboxes/createWhatsAppEmbeddedSignup': () => {
              throw new Error('demorou');
            },
            'inboxes/get': buscar,
          })
        ),
      }
    );
    await flushPromises();
  };

  beforeEach(() => {
    vi.useFakeTimers();
    estado.caixas = [];
    aoConectar = vi.fn();
    buscar = vi.fn(() => true);
    rodar.mockResolvedValue({ code: 'c', waba_id: 'w' });
  });
  afterEach(() => {
    wrapper.unmount();
    vi.useRealTimers();
  });

  it('a criação terminou depois do erro: percebe e segue', async () => {
    await abrir({ insistir: true });
    await facebook.conectar();
    expect(facebook.estado.value).toBe('nao-terminou');

    estado.caixas = [OFICIAL];
    await vi.advanceTimersByTimeAsync(10000);
    expect(aoConectar).toHaveBeenCalledTimes(1);
    expect(aoConectar).toHaveBeenCalledWith(50);
  });

  it('tentou de novo: a conferência anterior para', async () => {
    await abrir({ insistir: true });
    await facebook.conectar();
    rodar.mockReturnValue(new Promise(() => {}));
    facebook.conectar();
    buscar.mockClear();
    estado.caixas = [OFICIAL];
    await vi.advanceTimersByTimeAsync(30000);
    expect(buscar).not.toHaveBeenCalled();
    expect(facebook.estado.value).toBe('janela');
  });

  it('sem insistir, para no erro, como sempre', async () => {
    await abrir();
    await facebook.conectar();
    buscar.mockClear();
    await vi.advanceTimersByTimeAsync(30000);
    expect(buscar).not.toHaveBeenCalled();
  });
});
