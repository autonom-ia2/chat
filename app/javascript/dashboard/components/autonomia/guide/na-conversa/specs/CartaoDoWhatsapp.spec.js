import { mount, flushPromises } from '@vue/test-utils';
import { ref } from 'vue';
import WahaInboxAPI from 'dashboard/api/wahaInbox';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import { abrirWhatsapp } from 'dashboard/components-next/onboarding/com-guia/conectar/abrirWhatsapp';
import GuideNaConversa from '../../GuideNaConversa.vue';

const W = 'AUTONOMIA_GUIDE.NA_CONVERSA.WHATSAPP';
const J = 'ONBOARDING_TRAIL.COM_GUIA.CONECTAR';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: chave => chave, locale: { value: 'pt_BR' } }),
  I18nT: { props: ['keypath'], template: '<span>{{ keypath }}</span>' },
}));
const push = vi.fn();
vi.mock('vue-router', () => ({
  useRouter: () => ({ push }),
  useRoute: () => ({ params: { accountId: 7 } }),
}));
const noCelular = ref(false);
vi.mock('@vueuse/core', async importar => ({
  ...(await importar()),
  useMediaQuery: () => noCelular,
}));
vi.mock('qrcode', () => ({
  default: { toDataURL: async valor => `data:image/png,${valor}` },
}));
vi.mock('shared/helpers/clipboard', () => ({ copyTextToClipboard: vi.fn() }));
vi.mock(
  'dashboard/components-next/onboarding/com-guia/conectar/abrirWhatsapp',
  () => ({ abrirWhatsapp: vi.fn() })
);
vi.mock('dashboard/components-next/CampaignResult/quandoNaConta', () => ({
  useFusoDaConta: () => ref('America/Sao_Paulo'),
}));
vi.mock('dashboard/api/wahaInbox', () => ({
  default: { connection: vi.fn(), reconnect: vi.fn(), requestCode: vi.fn() },
}));
vi.mock('dashboard/api/wahaMemberConnection', () => ({ default: {} }));
vi.mock('dashboard/api/autonomia/inviteConnection', () => ({ default: {} }));

const CENTRO = {
  id: 5,
  name: 'Loja Centro',
  waha_phone_number: '+5511900000003',
  via: 'gestor',
};
const NORTE = { ...CENTRO, id: 6, name: 'Loja Norte' };

let wrapper;
const estado = data => WahaInboxAPI.connection.mockResolvedValue({ data });
const montar = async ({ caixas = [CENTRO], ...resto } = {}) => {
  wrapper = mount(GuideNaConversa, {
    props: { cartao: { tipo: 'whatsapp', caixas, ...resto } },
    global: {
      stubs: { PedirAoSuporte: { props: ['rotulo'], template: '<i />' } },
      mocks: { $t: chave => chave },
    },
  });
  await flushPromises();
};
const cena = () => wrapper.find('[data-cena]').attributes('data-cena');
const botao = texto =>
  wrapper.findAll('button').find(item => item.text().includes(texto));
const passar = async ms => {
  await vi.advanceTimersByTimeAsync(ms);
  await flushPromises();
};

describe('o QR Code do WhatsApp na conversa do Guia (#4253)', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    vi.clearAllMocks();
    noCelular.value = false;
    // O pedido religa a sessão: a consulta seguinte já a vê conectando.
    WahaInboxAPI.reconnect.mockImplementation(async () => {
      estado({ status: 'connecting' });
      return {};
    });
    WahaInboxAPI.requestCode.mockResolvedValue({ data: { code: 'K7XQ-4M2P' } });
  });
  afterEach(() => {
    wrapper.unmount();
    vi.useRealTimers();
  });

  it('caiu: pede o código sozinho, sem derrubar, e mostra o QR Code', async () => {
    estado({ status: 'disconnected' });
    await montar();
    expect(WahaInboxAPI.reconnect).toHaveBeenCalledWith(5, { onlyIfOut: true });

    estado({ status: 'awaiting_scan', qr: 'abc' });
    await passar(3000);
    expect(wrapper.find('[data-qr] img').attributes('src')).toContain('abc');
  });

  it('já conectado: diz e não pede nada', async () => {
    estado({ status: 'connected', connected: true });
    await montar();

    expect(wrapper.text()).toContain(`${W}.CONECTADO`);
    expect(WahaInboxAPI.reconnect).not.toHaveBeenCalled();
  });

  it('leu o código: mostra que está conectando e depois avisa sozinho', async () => {
    estado({ status: 'awaiting_scan', qr: 'abc' });
    await montar();
    estado({ status: 'connecting' });
    await passar(3000);
    expect(cena()).toBe('conectando');

    estado({ status: 'connected', connected: true });
    await passar(3000);
    expect(wrapper.text()).toContain(`${W}.CONECTADO_TEXTO`);
  });

  it('no celular, o código para colar e a saída se o aviso não chega', async () => {
    noCelular.value = true;
    copyTextToClipboard.mockResolvedValue();
    estado({ status: 'awaiting_scan', qr: 'abc' });
    await montar();
    expect(wrapper.find('[data-codigo]').text()).toBe('K7XQ-4M2P');

    await botao(`${J}.CODIGO.COPIAR`).trigger('click');
    await flushPromises();
    expect(copyTextToClipboard).toHaveBeenCalledWith('K7XQ-4M2P');
    expect(abrirWhatsapp).toHaveBeenCalled();

    await botao(`${J}.CODIGO.NAO_CHEGOU`).trigger('click');
    expect(cena()).toBe('aviso');
    expect(botao(`${J}.CODIGO.COPIAR_DE_NOVO`)).toBeTruthy();
  });

  it('no celular, ligando com outro número: o QR Code, porque não há código', async () => {
    noCelular.value = true;
    estado({ status: 'awaiting_scan', qr: 'abc', other_number: true });
    await montar();

    expect(cena()).toBe('qr');
    expect(botao(`${J}.VOLTAR_AO_CODIGO`)).toBeUndefined();
    expect(wrapper.text()).toContain(`${W}.PARA_O_NOVO`);
  });

  it('dois caíram: a pessoa toca em qual, e só ele é pedido', async () => {
    estado({ status: 'awaiting_scan', qr: 'abc' });
    await montar({ caixas: [CENTRO, NORTE] });
    expect(WahaInboxAPI.connection).not.toHaveBeenCalled();

    await botao('Loja Norte').trigger('click');
    await flushPromises();
    expect(WahaInboxAPI.connection.mock.calls.map(([id]) => id)).toEqual([6]);
    expect(cena()).toBe('qr');
  });

  it('dois caíram: um voltou, e o outro continua à mão', async () => {
    estado({ status: 'connected', connected: true });
    await montar({ caixas: [CENTRO, NORTE] });
    await botao('Loja Norte').trigger('click');
    await flushPromises();
    expect(wrapper.text()).toContain(`${W}.UM_VOLTOU`);
    expect(botao('Loja Norte')).toBeUndefined();

    await botao('Loja Centro').trigger('click');
    await flushPromises();
    expect(wrapper.findAll('button')).toHaveLength(0);
  });

  it('o celular errado leu: outro código começa do zero', async () => {
    estado({ status: 'connected', connected: true, wrong_phone: true });
    await montar();
    expect(cena()).toBe('outro');

    await botao(`${J}.ENTROU_OUTRO.BOTAO`).trigger('click');
    expect(WahaInboxAPI.reconnect).toHaveBeenCalledWith(5, {
      onlyIfOut: false,
    });
  });

  it('número bloqueado: leva à tela da conexão', async () => {
    estado({ status: 'banned' });
    await montar();
    await botao(`${W}.VER_O_QUE_FAZER`).trigger('click');

    expect(push).toHaveBeenCalledWith({
      name: 'settings_inbox_show',
      params: { accountId: 7, inboxId: 5, tab: 'connection' },
    });
  });

  describe('conversa reaberta', () => {
    it('não pede nada sozinha: um botão', async () => {
      estado({ status: 'disconnected' });
      await montar({ reaberta: true });
      expect(wrapper.text()).toContain(`${W}.CONTINUA_FORA`);
      expect(WahaInboxAPI.reconnect).not.toHaveBeenCalled();

      await botao(`${W}.MOSTRAR_QR`).trigger('click');
      await flushPromises();
      expect(WahaInboxAPI.reconnect).toHaveBeenCalledTimes(1);
    });

    it('voltou nesse meio-tempo: diz que está conectado', async () => {
      estado({ status: 'connected', connected: true });
      await montar({ reaberta: true });

      expect(wrapper.text()).toContain(`${W}.CONECTADO`);
    });

    it('com dois, só o que continua fora aparece', async () => {
      WahaInboxAPI.connection.mockImplementation(async id => ({
        data: id === 5 ? { connected: true } : { status: 'disconnected' },
      }));
      await montar({ caixas: [CENTRO, NORTE], reaberta: true });

      expect(botao('Loja Centro')).toBeUndefined();
      expect(botao('Loja Norte')).toBeTruthy();
    });

    it('o celular errado leu: não diz que voltou', async () => {
      estado({ status: 'connected', connected: true, wrong_phone: true });
      await montar({ reaberta: true });

      expect(cena()).toBe('outro');
    });

    it('no meio da leitura, segue de onde estava', async () => {
      estado({ status: 'awaiting_scan', qr: 'abc' });
      await montar({ reaberta: true });

      expect(cena()).toBe('qr');
    });
  });

  it('avisa quem rola a conversa quando muda de tamanho e quando sai', async () => {
    estado({ status: 'awaiting_scan', qr: 'abc' });
    await montar();
    expect(wrapper.emitted('mudou')).toBeTruthy();
    wrapper.unmount();
    expect(wrapper.emitted('saiu')).toHaveLength(1);
    await montar();
  });
});
