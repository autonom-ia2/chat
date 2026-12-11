import { mount, flushPromises } from '@vue/test-utils';
import { createStore } from 'vuex';
import WhatsappManualSetup from '../../../channels/WhatsappManualSetup.vue';
import WhatsappChannelAPI from 'dashboard/api/channel/whatsappChannel';
import { traduzir } from './apoio';

// #3651 PR 2 — dados da Meta, parte 5, na jornada: a conferência que acabou sem a Meta confirmar o endereço vira um
// aviso com o que fazer, e o erro cru da Meta fica guardado. Fora da jornada, a tela de sempre.

vi.mock('vue-i18n', async () => {
  const { traduzir: t } = await import('./apoio');
  return {
    useI18n: () => ({ t, te: chave => t(chave) !== chave }),
    I18nT: { template: '<span><slot /></span>' },
  };
});
vi.mock('vue-router', () => ({
  useRoute: () => ({ params: { accountId: '7' }, query: {} }),
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
}));
vi.mock('dashboard/api/channel/whatsappChannel', () => ({
  default: {
    connectManualSetup: vi.fn(),
    getManualWebhookStatus: vi.fn(),
    setupManualWebhook: vi.fn(),
    previewManualSetup: vi.fn(),
  },
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('shared/composables/useBranding', () => ({
  useBranding: () => ({ replaceInstallationName: texto => texto }),
}));

const ENDERECO = 'https://app.exemplo.com.br/webhooks/whatsapp/+5511900000008';
const ERRO_DA_META =
  '(#2200) Callback verification failed with the following errors: HTTP Status Code = 502';

const montar = semCabecalho =>
  mount(WhatsappManualSetup, {
    props: { semCabecalho },
    global: {
      plugins: [createStore({ actions: { 'inboxes/get': () => true } })],
      mocks: { $t: traduzir },
      stubs: {
        ManualSetupVideo: true,
        Icon: true,
        Input: true,
        Banner: { template: '<div data-banner><slot /></div>' },
        Button: {
          props: ['label', 'variant'],
          template:
            '<button :data-variant="variant || \'solid\'">{{ label }}</button>',
        },
        BotaoDaJornada: {
          props: { rotulo: String, secundario: Boolean },
          template:
            "<button :data-secundario=\"secundario ? 'sim' : 'nao'\">{{ rotulo }}</button>",
        },
        PedirAjudaAEquipe: {
          props: ['enderecoDasMensagens'],
          template:
            '<button data-pedir-ajuda :data-endereco="enderecoDasMensagens" />',
        },
      },
    },
  });

// Cria o canal e deixa a conferência terminar as 5 voltas sem a Meta confirmar o endereço.
const conectarSemEndereco = async wrapper => {
  WhatsappChannelAPI.connectManualSetup.mockResolvedValue({
    data: {
      id: 9,
      number_access: true,
      template_access: true,
      webhook_error: ERRO_DA_META,
    },
  });
  WhatsappChannelAPI.getManualWebhookStatus.mockResolvedValue({
    data: {
      callback_configured: false,
      callback_url: ENDERECO,
      subscription_verified: false,
    },
  });
  await wrapper.vm.connectNumber();
  await flushPromises();
  await vi.advanceTimersByTimeAsync(2000 * 6);
  await flushPromises();
};

describe('Dados da Meta, parte 5', () => {
  beforeEach(() => vi.useFakeTimers());
  afterEach(() => vi.useRealTimers());

  it('na jornada, a Meta não confirmou: aviso com o que fazer, "Conferir de novo" na frente e a resposta guardada', async () => {
    const wrapper = montar(true);
    await conectarSemEndereco(wrapper);

    // O título diz como a conferência acabou, não "Conferindo".
    expect(wrapper.find('[data-titulo-da-conferencia]').text()).toBe(
      'Falta a Meta confirmar o endereço'
    );
    expect(wrapper.text()).toContain(
      'O número já envia. As mensagens dos clientes ainda não chegam aqui.'
    );
    // O endereço não aparece para copiar: vai no e-mail do suporte.
    expect(wrapper.text()).not.toContain(ENDERECO);
    const aviso = wrapper.find('[data-nao-chegam]');
    expect(aviso.text()).toContain('As mensagens ainda não chegam aqui');
    expect(aviso.find('[data-pedir-ajuda]').attributes('data-endereco')).toBe(
      ENDERECO
    );
    // O erro cru da Meta não fica no topo, em inglês: só em "Ver o que a Meta respondeu".
    expect(wrapper.find('[data-banner]').exists()).toBe(false);
    expect(wrapper.text()).not.toContain('Conferindo…');
    expect(wrapper.text()).toContain('Ainda não');
    await wrapper.find('[data-ver-resposta-da-meta]').trigger('click');
    expect(aviso.find('[data-resposta-da-meta]').text()).toBe(ERRO_DA_META);

    // O principal primeiro, e o continuar avisa que segue sem as mensagens.
    const rodape = wrapper.findAll('[data-rodape-da-conferencia] button');
    expect(rodape.map(botao => botao.text())).toEqual([
      'Conferir de novo',
      'Continuar mesmo assim',
    ]);
    expect(rodape.map(botao => botao.attributes('data-secundario'))).toEqual([
      'nao',
      'sim',
    ]);
  });

  it('na jornada, a Meta confirmou: o título diz que conectou e o continuar vem na frente', async () => {
    const wrapper = montar(true);
    WhatsappChannelAPI.connectManualSetup.mockResolvedValue({
      data: { id: 9, number_access: true, template_access: true },
    });
    WhatsappChannelAPI.getManualWebhookStatus.mockResolvedValue({
      data: {
        callback_configured: true,
        callback_url: ENDERECO,
        subscription_verified: true,
      },
    });
    await wrapper.vm.connectNumber();
    await flushPromises();
    await vi.advanceTimersByTimeAsync(2000);
    await flushPromises();

    expect(wrapper.find('[data-titulo-da-conferencia]').text()).toBe(
      'O número está conectado'
    );
    expect(wrapper.text()).toContain('Falta só escolher quem atende.');
    expect(wrapper.find('[data-banner]').exists()).toBe(false);
    expect(wrapper.find('[data-nao-chegam]').exists()).toBe(false);
    const rodape = wrapper.findAll('[data-rodape-da-conferencia] button');
    expect(rodape.map(botao => botao.text())).toEqual([
      'Continuar',
      'Conferir de novo',
    ]);
    expect(rodape[0].attributes('data-secundario')).toBe('nao');
  });

  it('fora da jornada, a tela de sempre: o erro da Meta no topo, sem o aviso novo', async () => {
    const wrapper = montar(false);
    await conectarSemEndereco(wrapper);
    expect(wrapper.find('[data-nao-chegam]').exists()).toBe(false);
    expect(wrapper.find('[data-banner]').text()).toBe(ERRO_DA_META);
    expect(wrapper.text()).toContain(ENDERECO);
    expect(wrapper.find('[data-rodape-da-conferencia]').exists()).toBe(false);
  });
});
