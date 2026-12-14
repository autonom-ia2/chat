import { mount, flushPromises } from '@vue/test-utils';
import WhatsappHybridPage from '../WhatsappHybridPage.vue';
import WhatsappHybridAPI from 'dashboard/api/whatsappHybrid';
import { useAlert } from 'dashboard/composables';

vi.mock('dashboard/api/whatsappHybrid', () => ({
  default: {
    show: vi.fn(),
    pause: vi.fn(),
    resume: vi.fn(),
    connect: vi.fn(),
    reconnect: vi.fn(),
    disconnect: vi.fn(),
    updateSettings: vi.fn(),
  },
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

// Conta em Tóquio: as datas da aba seguem o fuso da conta, não o do navegador (o do teste).
vi.mock('dashboard/composables/useAccount', async () => {
  const { ref } = await import('vue');
  return {
    useAccount: () => ({ currentAccount: ref({ timezone: 'Asia/Tokyo' }) }),
  };
});

vi.mock('qrcode', () => ({
  default: { toDataURL: vi.fn(async value => `data:image/png;${value}`) },
}));

const translate = (key, params) => {
  if (params?.inbox) return `${key}|${params.inbox}`;
  if (params?.caixa) return `${key}|${params.caixa}`;
  if (params?.phone) return `${key}|${params.phone}`;
  if (params?.end) return `${key}|${params.end}`;
  return key;
};

vi.mock('vue-i18n', async () => {
  const { ref } = await import('vue');
  return { useI18n: () => ({ t: translate, locale: ref('pt_BR') }) };
});

const KEY = 'INBOX_MGMT.WHATSAPP_HYBRID';

const ButtonStub = {
  props: ['label'],
  emits: ['click'],
  template: '<button @click="$emit(\'click\')">{{ label }}</button>',
};

// O diálogo de confirmação: só mostra o texto e o botão de confirmar depois de aberto, como o real.
const DialogStub = {
  props: ['title', 'description', 'confirmButtonLabel'],
  emits: ['confirm'],
  data: () => ({ opened: false }),
  methods: {
    open() {
      this.opened = true;
    },
    close() {
      this.opened = false;
    },
  },
  template:
    '<div v-if="opened" data-test="dialog"><p>{{ description }}</p><button data-test="dialog-confirm" @click="$emit(\'confirm\')">{{ confirmButtonLabel }}</button></div>',
};

const mountPage = () =>
  mount(WhatsappHybridPage, {
    props: { inbox: { id: 7, name: 'Vendas' } },
    global: {
      mocks: { $t: translate },
      stubs: {
        Button: ButtonStub,
        Dialog: DialogStub,
        SidePanel: true,
        Switch: true,
        Checkbox: true,
        PedirAjudaAEquipe: {
          props: ['motivo', 'rotulo'],
          template:
            '<button data-pedir-ajuda :data-motivo="motivo" :data-rotulo="rotulo" />',
        },
      },
    },
  });

const connected = {
  available: true,
  status: 'connected',
  connected: true,
  paused: false,
  phone: '5511999993846',
  same_number: true,
  risk_accepted: true,
  same_number_inboxes: [],
};
const pausedState = {
  ...connected,
  status: 'disconnected',
  connected: false,
  paused: true,
};

const buttonWith = (wrapper, label) =>
  wrapper.findAll('button').find(button => button.text() === label);

describe('WhatsappHybridPage (chat#1487, gold standard)', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    vi.clearAllMocks();
  });

  afterEach(() => {
    vi.useRealTimers();
  });

  describe('não acumula consultas no servidor', () => {
    const pairing = {
      available: true,
      status: 'connecting',
      connected: false,
      paused: false,
      same_number_inboxes: [],
    };

    afterEach(() => vi.restoreAllMocks());

    it('com a resposta lenta, só há uma consulta por vez', async () => {
      let abertas = 0;
      let maximo = 0;
      WhatsappHybridAPI.show.mockResolvedValue({ data: pairing });
      mountPage();
      await flushPromises();
      WhatsappHybridAPI.show.mockImplementation(async () => {
        abertas += 1;
        maximo = Math.max(maximo, abertas);
        await new Promise(resolve => {
          setTimeout(resolve, 11 * 1000);
        });
        abertas -= 1;
        return { data: pairing };
      });

      await vi.advanceTimersByTimeAsync(60 * 1000);

      expect(maximo).toBe(1);
      expect(WhatsappHybridAPI.show.mock.calls.length).toBeGreaterThan(3);
    });

    it.each([
      ['pareando', pairing, 5, 20],
      ['conectado', connected, 0, 2],
    ])(
      '%s: com a aba escondida espaça ou para, e volta quando ela aparece',
      async (_, estado, escondidas, visiveis) => {
        WhatsappHybridAPI.show.mockResolvedValue({ data: estado });
        mountPage();
        await flushPromises();
        WhatsappHybridAPI.show.mockClear();
        const escondida = vi.spyOn(document, 'hidden', 'get');

        escondida.mockReturnValue(true);
        await vi.advanceTimersByTimeAsync(60 * 1000);
        expect(WhatsappHybridAPI.show).toHaveBeenCalledTimes(escondidas);

        WhatsappHybridAPI.show.mockClear();
        escondida.mockReturnValue(false);
        await vi.advanceTimersByTimeAsync(60 * 1000);
        expect(WhatsappHybridAPI.show).toHaveBeenCalledTimes(visiveis);
      }
    );
  });

  it('shows the dark hero with the connection chip', async () => {
    WhatsappHybridAPI.show.mockResolvedValue({ data: connected });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-hybrid-heroi]').text()).toContain(
      `${KEY}.HERO.TITLE`
    );
    expect(wrapper.find('[data-hybrid-selo]').text()).toBe(
      `${KEY}.STATUS.CONNECTED`
    );
    expect(wrapper.find('[data-situacao]').attributes('data-phase')).toBe(
      'connected'
    );
  });

  it('opens the confirmation when Pause is clicked and only pauses on confirm', async () => {
    WhatsappHybridAPI.show.mockResolvedValue({ data: connected });
    WhatsappHybridAPI.pause.mockResolvedValue({ data: pausedState });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-test="dialog"]').exists()).toBe(false);
    await buttonWith(wrapper, `${KEY}.PAUSE.BUTTON`).trigger('click');

    const dialog = wrapper.find('[data-test="dialog"]');
    expect(dialog.text()).toContain(`${KEY}.PAUSE.CONFIRM_TEXT`);
    expect(WhatsappHybridAPI.pause).not.toHaveBeenCalled();

    await dialog.find('[data-test="dialog-confirm"]').trigger('click');
    await flushPromises();

    expect(WhatsappHybridAPI.pause).toHaveBeenCalledWith(7);
    expect(wrapper.find('[data-hybrid-selo]').text()).toBe(
      `${KEY}.STATUS.PAUSED`
    );
    expect(wrapper.text()).toContain(`${KEY}.PAUSE.PAUSED_TITLE`);
    expect(wrapper.text()).not.toContain(`${KEY}.PAUSE.BUTTON`);
  });

  it('shows only Resume while paused, not the reconnect flow', async () => {
    WhatsappHybridAPI.show.mockResolvedValue({ data: pausedState });
    WhatsappHybridAPI.resume.mockResolvedValue({ data: connected });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-reconnect]').exists()).toBe(false);
    expect(wrapper.text()).not.toContain(`${KEY}.DISCONNECTED_HELP`);
    await buttonWith(wrapper, `${KEY}.PAUSE.RESUME`).trigger('click');
    await flushPromises();

    expect(WhatsappHybridAPI.resume).toHaveBeenCalledWith(7);
    expect(wrapper.find('[data-hybrid-selo]').text()).toBe(
      `${KEY}.STATUS.CONNECTED`
    );
  });

  it('falls into the QR flow when resuming needs a new pairing', async () => {
    WhatsappHybridAPI.show.mockResolvedValue({ data: pausedState });
    WhatsappHybridAPI.resume.mockResolvedValue({
      data: {
        ...pausedState,
        status: 'awaiting_scan',
        paused: false,
        qr: 'code-1',
      },
    });
    const wrapper = mountPage();
    await flushPromises();

    await buttonWith(wrapper, `${KEY}.PAUSE.RESUME`).trigger('click');
    await flushPromises();

    expect(wrapper.text()).toContain(`${KEY}.SCAN_TITLE`);
    expect(wrapper.find('img').attributes('src')).toContain('code-1');
  });

  it('asks before disconnecting, because it unlinks the phone', async () => {
    WhatsappHybridAPI.show.mockResolvedValue({ data: connected });
    WhatsappHybridAPI.disconnect.mockResolvedValue({});
    const wrapper = mountPage();
    await flushPromises();

    await buttonWith(wrapper, `${KEY}.DISCONNECT`).trigger('click');
    expect(WhatsappHybridAPI.disconnect).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain(`${KEY}.DISCONNECT_CONFIRM.TEXT`);

    const confirm = wrapper
      .findAll('[data-test="dialog-confirm"]')
      .find(button => button.text() === `${KEY}.DISCONNECT_CONFIRM.CONFIRM`);
    await confirm.trigger('click');
    await flushPromises();

    expect(WhatsappHybridAPI.disconnect).toHaveBeenCalledWith(7);
  });

  it('waiting for the IP: no spinner, a way to ask for help, and "give up" with its own truthful confirmation', async () => {
    WhatsappHybridAPI.show.mockResolvedValue({
      data: {
        ...connected,
        status: 'disconnected',
        connected: false,
        preparing: true,
      },
    });
    WhatsappHybridAPI.disconnect.mockResolvedValue({});
    const wrapper = mountPage();
    await flushPromises();

    const panel = wrapper.find('[data-hybrid-preparing]');
    expect(panel.text()).toContain(`${KEY}.WAITING_IP.TITLE`);
    // #3868: "costuma levar até 10 minutos"; a Ajuda só aparece depois disso.
    expect(panel.find('[data-pedir-ajuda]').exists()).toBe(false);
    await vi.advanceTimersByTimeAsync(10 * 60 * 1000);
    // #3731: o caminho até a equipe está ali, com o pedido já escrito. #3832: o link diz "Está demorando?".
    const ajuda = wrapper.find('[data-hybrid-preparing] [data-pedir-ajuda]');
    expect(ajuda.attributes('data-motivo')).toBe('PREPARANDO_NUMERO');
    expect(ajuda.attributes('data-rotulo')).toBe(
      'CANAIS_DE_ATENDIMENTO.CANAL.CONEXAO.DEMORANDO'
    );
    expect(panel.find('.animate-spin').exists()).toBe(false);
    expect(buttonWith(wrapper, `${KEY}.DISCONNECT`)).toBeUndefined();

    await buttonWith(wrapper, `${KEY}.GIVE_UP.LABEL`).trigger('click');
    expect(wrapper.text()).toContain(`${KEY}.GIVE_UP.CONFIRM.TEXT`);
    expect(wrapper.text()).not.toContain(`${KEY}.DISCONNECT_CONFIRM.TEXT`);

    const confirm = wrapper
      .findAll('[data-test="dialog-confirm"]')
      .find(button => button.text() === `${KEY}.GIVE_UP.CONFIRM.CONFIRM`);
    await confirm.trigger('click');
    await flushPromises();

    expect(WhatsappHybridAPI.disconnect).toHaveBeenCalledWith(7);
    expect(useAlert).toHaveBeenCalledWith(`${KEY}.GIVE_UP.DONE`);
  });

  it('paused while waiting for the IP: warns that Resume still leads to a wait', async () => {
    WhatsappHybridAPI.show.mockResolvedValue({
      data: { ...pausedState, preparing: true },
    });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-paused-preparing]').text()).toBe(
      `${KEY}.PAUSE.PAUSED_PREPARING`
    );
  });

  it('keeps one main action for a stopped connection: a new QR code', async () => {
    WhatsappHybridAPI.show.mockResolvedValue({
      data: { ...connected, status: 'failed', connected: false },
    });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-situacao]').attributes('data-phase')).toBe(
      'stopped'
    );
    expect(wrapper.text()).toContain(`${KEY}.REMOVED_TITLE`);
    expect(wrapper.find('[data-reconnect]').exists()).toBe(true);
    expect(wrapper.find('[data-pause]').exists()).toBe(false);
  });

  it('#3407: tries again by itself while a paused session is starting again, and warns only after that', async () => {
    WhatsappHybridAPI.show.mockResolvedValue({
      data: { ...connected, status: 'failed', connected: false },
    });
    WhatsappHybridAPI.reconnect.mockRejectedValue({
      response: { data: { error: 'waking' } },
    });
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-reconnect]').trigger('click');
    await flushPromises();
    expect(useAlert).not.toHaveBeenCalled();

    await vi.advanceTimersByTimeAsync(4 * 3000);
    await flushPromises();

    expect(WhatsappHybridAPI.reconnect).toHaveBeenCalledTimes(5);
    expect(useAlert).toHaveBeenCalledWith(`${KEY}.ERRORS.WAKING`);
  });

  it('#3407: the session is up on the next try: nothing to tap again', async () => {
    WhatsappHybridAPI.show.mockResolvedValue({
      data: { ...connected, status: 'failed', connected: false },
    });
    WhatsappHybridAPI.reconnect
      .mockRejectedValueOnce({ response: { data: { error: 'waking' } } })
      .mockResolvedValueOnce({ data: {} });
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-reconnect]').trigger('click');
    await vi.advanceTimersByTimeAsync(3000);
    await flushPromises();

    expect(WhatsappHybridAPI.reconnect).toHaveBeenCalledTimes(2);
    expect(useAlert).not.toHaveBeenCalled();
  });

  describe('#3407: the WhatsApp server does not answer a request', () => {
    const notConnected = {
      available: true,
      connected: false,
      status: 'not_connected',
      same_number_inboxes: [],
    };
    const pairing = { ...notConnected, status: 'connecting', qr: 'codigo' };
    const stopped = { ...connected, status: 'failed', connected: false };
    const engineDown = {
      response: { status: 503, data: { error: 'engine_unavailable' } },
    };

    // O servidor cria a conexão antes de falhar: quando ele volta, ela aparece desconectada, e a tela conecta assim mesmo.
    it('connects by itself as soon as the server answers', async () => {
      WhatsappHybridAPI.show.mockResolvedValue({ data: notConnected });
      WhatsappHybridAPI.connect
        .mockRejectedValueOnce(engineDown)
        .mockResolvedValueOnce({ data: pairing });
      const wrapper = mountPage();
      await flushPromises();

      await buttonWith(wrapper, `${KEY}.CONNECT`).trigger('click');
      WhatsappHybridAPI.show.mockResolvedValue({
        data: { ...notConnected, status: 'disconnected' },
      });
      await flushPromises();
      expect(useAlert).not.toHaveBeenCalled();
      expect(wrapper.text()).toContain(`${KEY}.ENGINE_DOWN`);
      expect(wrapper.text()).toContain(`${KEY}.ENGINE_DOWN_QR`);

      await vi.advanceTimersByTimeAsync(12 * 1000);
      await flushPromises();

      expect(WhatsappHybridAPI.connect).toHaveBeenCalledTimes(2);
      expect(wrapper.find('[data-situacao]').attributes('data-phase')).toBe(
        'pairing'
      );
      wrapper.unmount();
    });

    it('asks for the new QR code by itself, but never on top of a phone that came back', async () => {
      WhatsappHybridAPI.show.mockResolvedValue({ data: stopped });
      WhatsappHybridAPI.reconnect.mockRejectedValueOnce(engineDown);
      const wrapper = mountPage();
      await flushPromises();

      await wrapper.find('[data-reconnect]').trigger('click');
      await flushPromises();
      expect(wrapper.find('[data-hybrid-error]').exists()).toBe(true);

      WhatsappHybridAPI.show.mockResolvedValue({ data: connected });
      await vi.advanceTimersByTimeAsync(12 * 1000);
      await flushPromises();

      expect(WhatsappHybridAPI.reconnect).toHaveBeenCalledTimes(1);
      expect(wrapper.find('[data-situacao]').attributes('data-phase')).toBe(
        'connected'
      );
      wrapper.unmount();
    });

    it('a new QR code asked while pairing is not asked again: the phone may have just read the last one', async () => {
      WhatsappHybridAPI.show.mockResolvedValue({ data: pairing });
      WhatsappHybridAPI.reconnect.mockRejectedValueOnce(engineDown);
      const wrapper = mountPage();
      await flushPromises();

      await buttonWith(wrapper, `${KEY}.NEW_QR`).trigger('click');
      await flushPromises();
      await vi.advanceTimersByTimeAsync(12 * 1000);
      await flushPromises();

      expect(WhatsappHybridAPI.reconnect).toHaveBeenCalledTimes(1);
      wrapper.unmount();
    });

    it('nothing is asked after leaving the screen', async () => {
      WhatsappHybridAPI.show.mockResolvedValue({ data: stopped });
      WhatsappHybridAPI.reconnect.mockRejectedValueOnce(engineDown);
      let answer;
      const wrapper = mountPage();
      await flushPromises();

      await wrapper.find('[data-reconnect]').trigger('click');
      await flushPromises();
      WhatsappHybridAPI.show.mockImplementation(
        () =>
          new Promise(resolve => {
            answer = resolve;
          })
      );
      await vi.advanceTimersByTimeAsync(12 * 1000);
      wrapper.unmount();
      answer({ data: stopped });
      await flushPromises();

      expect(WhatsappHybridAPI.reconnect).toHaveBeenCalledTimes(1);
    });

    it('keeps saying it will pick up while the server is still down', async () => {
      WhatsappHybridAPI.show.mockResolvedValueOnce({ data: notConnected });
      WhatsappHybridAPI.show.mockRejectedValue(engineDown);
      WhatsappHybridAPI.connect.mockRejectedValue(engineDown);
      const wrapper = mountPage();
      await flushPromises();

      await buttonWith(wrapper, `${KEY}.CONNECT`).trigger('click');
      await vi.advanceTimersByTimeAsync(12 * 1000);
      await flushPromises();

      expect(wrapper.text()).toContain(`${KEY}.ENGINE_DOWN_QR`);
      expect(WhatsappHybridAPI.connect).toHaveBeenCalledTimes(1);
      wrapper.unmount();
    });
  });

  it('#3407: resuming with the server down picks up by itself, even with the browser tab hidden', async () => {
    WhatsappHybridAPI.show.mockResolvedValue({ data: pausedState });
    WhatsappHybridAPI.resume
      .mockRejectedValueOnce({
        response: { status: 503, data: { error: 'engine_unavailable' } },
      })
      .mockResolvedValueOnce({ data: connected });
    const wrapper = mountPage();
    await flushPromises();

    await buttonWith(wrapper, `${KEY}.PAUSE.RESUME`).trigger('click');
    await flushPromises();
    expect(wrapper.text()).toContain(`${KEY}.ENGINE_DOWN_RESUME`);

    const hidden = vi.spyOn(document, 'hidden', 'get').mockReturnValue(true);
    await vi.advanceTimersByTimeAsync(12 * 1000);
    await flushPromises();
    hidden.mockRestore();

    expect(WhatsappHybridAPI.resume).toHaveBeenCalledTimes(2);
    expect(wrapper.find('[data-situacao]').attributes('data-phase')).toBe(
      'connected'
    );
    wrapper.unmount();
  });

  it('#3407: after 10 minutes without the server, it keeps trying and also shows the link to ask support for help', async () => {
    WhatsappHybridAPI.show.mockRejectedValue({
      response: { status: 503, data: { error: 'engine_unavailable' } },
    });
    const wrapper = mountPage();
    await flushPromises();

    await vi.advanceTimersByTimeAsync(9 * 60 * 1000);
    expect(wrapper.find('[data-hybrid-help]').exists()).toBe(false);

    await vi.advanceTimersByTimeAsync(60 * 1000);
    // #3868: um link só, "Está demorando? Pedir ajuda ao suporte", como na parte nova.
    const ajuda = wrapper.find('[data-hybrid-help]');
    expect(ajuda.attributes('data-motivo')).toBe('CONEXAO_SEM_RESPOSTA');
    expect(ajuda.attributes('data-rotulo')).toBe(
      'CANAL_24H.FORA_DO_AR.DEMORANDO'
    );
    const calls = WhatsappHybridAPI.show.mock.calls.length;

    WhatsappHybridAPI.show.mockResolvedValue({ data: connected });
    await vi.advanceTimersByTimeAsync(12 * 1000);
    expect(WhatsappHybridAPI.show.mock.calls.length).toBeGreaterThan(calls);
    expect(wrapper.find('[data-hybrid-help]').exists()).toBe(false);
    wrapper.unmount();
  });

  it('#3407: any error opening the tab: it says so and tries again by itself', async () => {
    WhatsappHybridAPI.show.mockRejectedValueOnce(new Error('down'));
    WhatsappHybridAPI.show.mockResolvedValue({ data: connected });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.text()).toContain(`${KEY}.LOAD_ERROR`);
    expect(wrapper.text()).toContain(`${KEY}.LOAD_RETRYING`);
    await vi.advanceTimersByTimeAsync(12 * 1000);
    await flushPromises();

    expect(wrapper.find('[data-situacao]').attributes('data-phase')).toBe(
      'connected'
    );
    wrapper.unmount();
  });

  it('warns about a wrong phone and hides risk, routing and pause', async () => {
    WhatsappHybridAPI.show.mockResolvedValue({
      data: { ...connected, same_number: false },
    });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.text()).toContain(`${KEY}.STATE.WRONG_NUMBER_TITLE`);
    expect(wrapper.find('[data-hybrid-risk]').exists()).toBe(false);
    expect(wrapper.find('[data-hybrid-routing]').exists()).toBe(false);
    expect(wrapper.find('[data-pause]').exists()).toBe(false);
  });

  it('#3407: a second tap while it is still asking does not ask again', async () => {
    WhatsappHybridAPI.show.mockResolvedValue({
      data: { ...connected, status: 'failed', connected: false },
    });
    WhatsappHybridAPI.reconnect.mockRejectedValue({
      response: { data: { error: 'waking' } },
    });
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-reconnect]').trigger('click');
    await wrapper.find('[data-reconnect]').trigger('click');
    await flushPromises();

    expect(WhatsappHybridAPI.reconnect).toHaveBeenCalledTimes(1);
  });

  it('#3407: leaving the tab stops the tries', async () => {
    WhatsappHybridAPI.show.mockResolvedValue({
      data: { ...connected, status: 'failed', connected: false },
    });
    WhatsappHybridAPI.reconnect.mockRejectedValue({
      response: { data: { error: 'waking' } },
    });
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-reconnect]').trigger('click');
    await flushPromises();
    wrapper.unmount();
    await vi.advanceTimersByTimeAsync(4 * 3000);
    await flushPromises();

    expect(WhatsappHybridAPI.reconnect).toHaveBeenCalledTimes(1);
  });

  it('#3407: a wrong phone has the button to connect the right one, right there', async () => {
    WhatsappHybridAPI.show.mockResolvedValue({
      data: { ...connected, same_number: false },
    });
    WhatsappHybridAPI.reconnect.mockResolvedValue({ data: {} });
    const wrapper = mountPage();
    await flushPromises();

    const button = wrapper.find('[data-hybrid-right-phone]');
    expect(button.text()).toBe(`${KEY}.CONNECT_RIGHT_PHONE`);
    await button.trigger('click');
    await flushPromises();

    expect(WhatsappHybridAPI.reconnect).toHaveBeenCalledWith(7);
  });

  it('#3407: a connected right phone has no such button', async () => {
    WhatsappHybridAPI.show.mockResolvedValue({ data: connected });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-hybrid-right-phone]').exists()).toBe(false);
  });

  it('shows the WhatsApp restriction (#1480/#1481) when connected', async () => {
    WhatsappHybridAPI.show.mockResolvedValue({
      data: { ...connected, timelock: { active: true } },
    });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-hybrid-timelock]').text()).toContain(
      `${KEY}.TIMELOCK.NO_END`
    );
  });

  it('writes the restriction end in the account time zone', async () => {
    // 2026-10-14 02:30 UTC = 14/10 11:30 em Tóquio.
    const endsAt = Date.UTC(2026, 9, 14, 2, 30) / 1000;
    vi.setSystemTime(Date.UTC(2026, 9, 13, 20, 0));
    WhatsappHybridAPI.show.mockResolvedValue({
      data: { ...connected, timelock: { active: true, ends_at: endsAt } },
    });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-hybrid-timelock]').text()).toBe(
      `${KEY}.TIMELOCK.UNTIL|14/10, 11:30`
    );
  });

  it('shows the connected phone formatted, not raw digits', async () => {
    WhatsappHybridAPI.show.mockResolvedValue({
      data: { ...connected, phone: '551140001487' },
    });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-situacao]').text()).toContain(
      `${KEY}.CONNECTED_HELP|+55 11 4000-1487`
    );
  });

  it('says the QR expired in the chip, like the title', async () => {
    WhatsappHybridAPI.show.mockResolvedValue({
      data: { ...connected, status: 'failed', connected: false, phone: null },
    });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-hybrid-selo]').text()).toBe(
      `${KEY}.STATUS.EXPIRED`
    );
  });

  it('hides "use a code instead" once the code is on screen', async () => {
    WhatsappHybridAPI.show.mockResolvedValue({
      data: {
        ...connected,
        status: 'awaiting_scan',
        connected: false,
        qr: 'q',
      },
    });
    WhatsappHybridAPI.requestCode = vi.fn().mockResolvedValue({
      data: { code: 'ABCD-1234' },
    });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-use-code]').exists()).toBe(true);
    await wrapper.find('[data-use-code]').trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-pairing-code]').text()).toBe('ABCD-1234');
    expect(wrapper.find('[data-use-code]').exists()).toBe(false);
  });

  it('shows the 14-day reminder when connected or paused', async () => {
    WhatsappHybridAPI.show.mockResolvedValue({ data: connected });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-test="app-reminder"]').text()).toContain(
      `${KEY}.NOTICES.APP_EVERY_14_DAYS`
    );
  });

  it('warns about the same number in another WhatsApp API inbox, before connecting too', async () => {
    WhatsappHybridAPI.show.mockResolvedValue({
      data: {
        available: true,
        status: 'not_connected',
        connected: false,
        same_number_inboxes: [{ id: 12, nome: 'Vendas WhatsApp' }],
      },
    });
    WhatsappHybridAPI.connect.mockResolvedValue({
      data: {
        ...connected,
        status: 'awaiting_scan',
        connected: false,
        qr: 'q',
      },
    });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-test="same-number"]').text()).toContain(
      `${KEY}.NOTICES.SAME_NUMBER|Vendas WhatsApp`
    );
    expect(wrapper.find('[data-test="app-reminder"]').exists()).toBe(false);
    expect(wrapper.find('[data-hybrid-more]').exists()).toBe(false);
    const order = wrapper
      .findAll('[data-connect-order] li')
      .map(item => item.text());
    expect(order).toEqual([
      `1 ${KEY}.CONNECT_ORDER.STEP_1`,
      `2 ${KEY}.CONNECT_ORDER.STEP_2`,
      `3 ${KEY}.CONNECT_ORDER.STEP_3`,
    ]);

    await buttonWith(wrapper, `${KEY}.CONNECT`).trigger('click');
    await flushPromises();
    expect(WhatsappHybridAPI.connect).toHaveBeenCalledWith(7);
    expect(wrapper.text()).toContain(`${KEY}.SCAN_TITLE`);
  });

  it('#3388: the WhatsApp server did not answer: the tab comes back by itself when it does', async () => {
    vi.useFakeTimers();
    WhatsappHybridAPI.show.mockReset();
    WhatsappHybridAPI.show.mockRejectedValue({
      response: { status: 503, data: { error: 'engine_unavailable' } },
    });
    const wrapper = mountPage();
    await flushPromises();
    expect(wrapper.find('[data-hybrid-error]').exists()).toBe(true);

    await vi.advanceTimersByTimeAsync(60 * 1000);
    expect(WhatsappHybridAPI.show).toHaveBeenCalledTimes(6);

    WhatsappHybridAPI.show.mockResolvedValue({ data: connected });
    await vi.advanceTimersByTimeAsync(12 * 1000);
    expect(wrapper.find('[data-situacao]').attributes('data-phase')).toBe(
      'connected'
    );
    wrapper.unmount();
    vi.useRealTimers();
  });

  it('says it could not open the tab and offers to try again', async () => {
    WhatsappHybridAPI.show.mockRejectedValueOnce(new Error('down'));
    WhatsappHybridAPI.show.mockResolvedValueOnce({ data: connected });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-hybrid-error]').attributes('role')).toBe(
      'alert'
    );
    await buttonWith(wrapper, `${KEY}.RETRY`).trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-situacao]').attributes('data-phase')).toBe(
      'connected'
    );
  });
});
