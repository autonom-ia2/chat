import { mount, flushPromises } from '@vue/test-utils';
import { createStore } from 'vuex';
import ConnectionPage from '../ConnectionPage.vue';
import WahaInboxAPI from 'dashboard/api/wahaInbox';

vi.mock('dashboard/api/wahaInbox', () => ({
  default: { connection: vi.fn(), reconnect: vi.fn(), trazida: vi.fn() },
}));

vi.mock('qrcode', () => ({
  default: { toDataURL: vi.fn(async value => `data:image/png;${value}`) },
}));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) => (params ? `${key}|${params.time}` : key),
    locale: { value: 'pt_BR' },
  }),
}));

const push = vi.fn();
vi.mock('vue-router', () => ({
  useRouter: () => ({ push }),
  useRoute: () => ({ params: { accountId: '1' } }),
}));

const KEY = 'INBOX_MGMT.WAHA_CONNECTION';
const TELA = 'CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO';
const SLOW_POLL = 12 * 1000;
// #3407 frente D: o endereço da nossa equipe, que cada instalação configura. Vazio: "Pedir ajuda" abre a Central.
let globalConfig = {};

const mountPage = (props = {}) =>
  mount(ConnectionPage, {
    props: { inbox: { id: 7, name: 'Comercial' }, ...props },
    global: {
      plugins: [
        createStore({
          getters: {
            getCurrentAccountId: () => 1,
            'accounts/getAccount': () => () => ({ timezone: 'UTC' }),
            'globalConfig/get': () => globalConfig,
            getCurrentUser: () => ({ available_name: 'Ana' }),
          },
        }),
      ],
      stubs: {
        NextButton: {
          props: ['label'],
          emits: ['click'],
          template: '<button @click="$emit(\'click\')">{{ label }}</button>',
        },
      },
    },
  });

// #3731: "Pedir ajuda ao suporte" é o caminho até a equipe, não uma ação da conexão.
const acoes = wrapper =>
  wrapper
    .findAll('button')
    .filter(botao => botao.attributes('data-pedir-ajuda') === undefined);
const pedeAjuda = wrapper => wrapper.find('[data-pedir-ajuda]').exists();

const connectionReturns = data =>
  WahaInboxAPI.connection.mockResolvedValue({ data });

describe('ConnectionPage (WhatsApp via QR)', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    vi.clearAllMocks();
    globalConfig = {};
  });

  afterEach(() => {
    vi.useRealTimers();
  });

  it('shows the QR with the time left to scan', async () => {
    connectionReturns({ status: 'awaiting_scan', phone: '', qr: 'code-1' });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('img').attributes('src')).toContain('code-1');
    expect(wrapper.text()).toContain(`${KEY}.TIME_LEFT|2:40`);
    expect(wrapper.text()).not.toContain(`${TELA}.VENCEU`);
  });

  it('counts the next QR as a later code in the pairing window', async () => {
    connectionReturns({ status: 'awaiting_scan', phone: '', qr: 'code-1' });
    const wrapper = mountPage();
    await flushPromises();

    connectionReturns({ status: 'awaiting_scan', phone: '', qr: 'code-2' });
    await vi.advanceTimersByTimeAsync(3000);

    expect(wrapper.find('img').attributes('src')).toContain('code-2');
    expect(wrapper.text()).toContain(`${KEY}.TIME_LEFT|1:40`);
  });

  it('replaces the endless spinner with an expired state and a clear action', async () => {
    connectionReturns({ status: 'failed', phone: '', qr: null });
    WahaInboxAPI.reconnect.mockResolvedValue({
      data: { status: 'connecting' },
    });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.text()).toContain(`${TELA}.VENCEU`);
    expect(wrapper.find('img').exists()).toBe(false);

    const buttons = wrapper.findAll('button');
    expect(buttons).toHaveLength(1);
    await buttons[0].trigger('click');
    await flushPromises();

    expect(WahaInboxAPI.reconnect).toHaveBeenCalledWith(7);
  });

  it('shows the connected state without QR or reconnect button', async () => {
    connectionReturns({ status: 'connected', phone: '5511', qr: null });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.text()).toContain(`${KEY}.CONNECTED_HELP`);
    expect(wrapper.find('img').exists()).toBe(false);
    expect(acoes(wrapper)).toHaveLength(0);
  });

  it('keeps the QR and its countdown when one poll comes back without a code', async () => {
    connectionReturns({ status: 'awaiting_scan', phone: '', qr: 'code-1' });
    const wrapper = mountPage();
    await flushPromises();

    connectionReturns({ status: 'awaiting_scan', phone: '', qr: null });
    await vi.advanceTimersByTimeAsync(3000);
    connectionReturns({ status: 'awaiting_scan', phone: '', qr: 'code-1' });
    await vi.advanceTimersByTimeAsync(3000);

    expect(wrapper.find('img').attributes('src')).toContain('code-1');
    expect(wrapper.text()).toContain(`${KEY}.TIME_LEFT|2:34`);
  });

  it('tells a stopped session apart from an expired QR', async () => {
    connectionReturns({ status: 'disconnected', phone: '', qr: null });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.text()).toContain(
      'CONVERSA_CANAL.WHATSAPP_CAIU.DESCONECTADO'
    );
    expect(wrapper.text()).not.toContain(`${TELA}.VENCEU`);
  });

  it('ignores a poll answer that arrives after a newer one', async () => {
    let answerOld;
    connectionReturns({ status: 'failed', phone: '', qr: null });
    WahaInboxAPI.reconnect.mockResolvedValue({ data: {} });
    const wrapper = mountPage();
    await flushPromises();
    WahaInboxAPI.connection
      .mockImplementationOnce(
        () =>
          new Promise(resolve => {
            answerOld = resolve;
          })
      )
      .mockResolvedValue({
        data: { status: 'awaiting_scan', phone: '', qr: 'code-new' },
      });
    await vi.advanceTimersByTimeAsync(SLOW_POLL);
    await wrapper.get('button').trigger('click');
    await flushPromises();

    answerOld({ data: { status: 'failed', phone: '', qr: null } });
    await flushPromises();

    expect(wrapper.text()).not.toContain(`${TELA}.VENCEU`);
    expect(wrapper.find('img').attributes('src')).toContain('code-new');
  });

  describe('não acumula consultas no servidor', () => {
    afterEach(() => vi.restoreAllMocks());

    it.each(['connecting', 'awaiting_scan', 'failed', 'unknown'])(
      'com a resposta lenta e a caixa em %s, só há uma consulta por vez',
      async estado => {
        connectionReturns({ status: estado, phone: '', qr: null });
        mountPage();
        await flushPromises();
        let abertas = 0;
        let maximo = 0;
        WahaInboxAPI.connection.mockImplementation(async () => {
          abertas += 1;
          maximo = Math.max(maximo, abertas);
          await new Promise(resolve => {
            setTimeout(resolve, 11 * 1000);
          });
          abertas -= 1;
          return { data: { status: estado, phone: '', qr: null } };
        });

        await vi.advanceTimersByTimeAsync(120 * 1000);

        expect(maximo).toBe(1);
        expect(WahaInboxAPI.connection.mock.calls.length).toBeGreaterThan(3);
      }
    );

    it.each([
      ['connecting', 20],
      ['awaiting_scan', 20],
      ['failed', 5],
      ['disconnected', 5],
      ['unknown', 5],
      ['connected', 5],
    ])(
      'com a caixa em %s, faz %i consultas em um minuto',
      async (estado, vezes) => {
        connectionReturns({ status: estado, phone: '', qr: null });
        mountPage();
        await flushPromises();
        WahaInboxAPI.connection.mockClear();

        await vi.advanceTimersByTimeAsync(60 * 1000);

        expect(WahaInboxAPI.connection).toHaveBeenCalledTimes(vezes);
      }
    );

    it.each(['failed', 'disconnected', 'unknown', 'connected'])(
      'com a aba escondida e a caixa em %s não consulta, e volta quando ela aparece',
      async estado => {
        connectionReturns({ status: estado, phone: '', qr: null });
        mountPage();
        await flushPromises();
        WahaInboxAPI.connection.mockClear();
        const escondida = vi.spyOn(document, 'hidden', 'get');

        escondida.mockReturnValue(true);
        await vi.advanceTimersByTimeAsync(60 * 1000);
        expect(WahaInboxAPI.connection).not.toHaveBeenCalled();

        escondida.mockReturnValue(false);
        await vi.advanceTimersByTimeAsync(SLOW_POLL);
        expect(WahaInboxAPI.connection).toHaveBeenCalledTimes(1);
      }
    );

    it('com a aba escondida no pareamento, consulta devagar e o tempo que resta continua certo', async () => {
      const inicio = Date.now();
      const codigoDaHora = () => {
        const segundos = (Date.now() - inicio) / 1000;
        return segundos < 60 ? 1 : 2 + Math.floor((segundos - 60) / 20);
      };
      WahaInboxAPI.connection.mockImplementation(async () => ({
        data: {
          status: 'awaiting_scan',
          phone: '',
          qr: `code-${codigoDaHora()}`,
        },
      }));
      const wrapper = mountPage();
      await flushPromises();
      WahaInboxAPI.connection.mockClear();
      const escondida = vi.spyOn(document, 'hidden', 'get');

      escondida.mockReturnValue(true);
      await vi.advanceTimersByTimeAsync(120 * 1000);
      expect(WahaInboxAPI.connection).toHaveBeenCalledTimes(10);

      escondida.mockReturnValue(false);
      await vi.advanceTimersByTimeAsync(3000);
      expect(wrapper.find('img').attributes('src')).toContain('code-5');
      const [, depois] = wrapper.text().split(`${KEY}.TIME_LEFT|`);
      expect(['0:37', '0:38', '0:39', '0:40']).toContain(depois.slice(0, 4));
    });

    it('depois de uma consulta que falhou, continua consultando', async () => {
      WahaInboxAPI.connection.mockRejectedValue(new Error('rede'));
      const wrapper = mountPage();
      await flushPromises();

      connectionReturns({ status: 'awaiting_scan', phone: '', qr: 'code-1' });
      await vi.advanceTimersByTimeAsync(SLOW_POLL);

      expect(wrapper.find('img').attributes('src')).toContain('code-1');
    });
  });

  describe('#3326: a caixa que caiu', () => {
    const FORA = {
      id: 7,
      name: 'Comercial',
      waha_phone_number: '+5511900000003',
      waha_desconectada: true,
      waha_desconectada_desde: 1796230000,
    };
    const voltaDepoisDeCair = async (props, conectada = {}) => {
      connectionReturns({ status: 'disconnected', phone: '', qr: null });
      const wrapper = mountPage(props);
      await flushPromises();
      connectionReturns({
        status: 'connected',
        connected: true,
        phone: '5511900000003',
        ...conectada,
      });
      await vi.advanceTimersByTimeAsync(SLOW_POLL);
      return wrapper;
    };

    it('diz que está verificando até a primeira resposta', async () => {
      WahaInboxAPI.connection.mockReturnValue(new Promise(() => {}));
      const wrapper = mountPage();
      await flushPromises();

      expect(wrapper.text()).toContain(`${TELA}.VERIFICANDO`);
      expect(wrapper.text()).not.toContain(`${TELA}.SEM_RESPOSTA`);
    });

    it.each([
      [
        'o motor não respondeu',
        () => connectionReturns({ status: 'unknown', phone: '' }),
      ],
      [
        'a consulta falhou',
        () => WahaInboxAPI.connection.mockRejectedValue(new Error('rede')),
      ],
    ])(
      '%s: diz que não deu para ver, e o botão pede sem desfazer a caixa boa (#3390)',
      async (_, cai) => {
        cai();
        const wrapper = mountPage();
        await flushPromises();
        expect(wrapper.text()).toContain(`${TELA}.SEM_RESPOSTA`);

        WahaInboxAPI.reconnect.mockResolvedValue({});
        connectionReturns({ status: 'awaiting_scan', phone: '', qr: 'code-1' });
        await wrapper.get('button').trigger('click');
        await flushPromises();

        expect(WahaInboxAPI.reconnect).toHaveBeenCalledWith(7, {
          onlyIfOut: true,
        });
        expect(wrapper.find('img').attributes('src')).toContain('code-1');
      }
    );

    it('a sessão não existe mais no motor: aparece desconectada, e o botão pede sem desfazer a que já voltou', async () => {
      connectionReturns({
        status: 'disconnected',
        session_missing: true,
        phone: '',
        qr: null,
      });
      const wrapper = mountPage();
      await flushPromises();
      expect(wrapper.text()).not.toContain(`${TELA}.SEM_RESPOSTA`);
      expect(wrapper.text()).toContain(`${TELA}.PASSO_BOTAO`);

      WahaInboxAPI.reconnect.mockResolvedValue({});
      connectionReturns({ status: 'awaiting_scan', phone: '', qr: 'code-1' });
      await wrapper.get('button').trigger('click');
      await flushPromises();

      expect(WahaInboxAPI.reconnect).toHaveBeenCalledWith(7, {
        onlyIfOut: true,
      });
      expect(wrapper.find('img').attributes('src')).toContain('code-1');
    });

    it('sem ver o estado, e a caixa estava conectada: mostra que está conectada', async () => {
      connectionReturns({ status: 'unknown', phone: '' });
      const wrapper = mountPage();
      await flushPromises();
      WahaInboxAPI.reconnect.mockResolvedValue({});
      connectionReturns({ status: 'connected', connected: true, phone: '' });
      await wrapper.get('button').trigger('click');
      await flushPromises();

      expect(wrapper.text()).toContain(`${KEY}.CONNECTED_HELP`);
    });

    it('sem ver o estado, e o pedido falhou duas vezes: diz que não deu, e continua tentando sozinha (#3407)', async () => {
      connectionReturns({ status: 'unknown', phone: '' });
      const wrapper = mountPage();
      await flushPromises();
      WahaInboxAPI.reconnect.mockRejectedValue(new Error('motor'));
      await wrapper.get('button').trigger('click');
      await flushPromises();
      expect(wrapper.find('[data-conexao="nao-deu"]').exists()).toBe(false);

      await vi.advanceTimersByTimeAsync(5 * 1000);
      expect(WahaInboxAPI.reconnect).toHaveBeenCalledTimes(2);
      expect(wrapper.get('[data-conexao="nao-deu"]').text()).toContain(
        `${TELA}.NAO_DEU_TITULO`
      );
      expect(wrapper.get('button').text()).toBe(`${TELA}.TENTAR_AGORA`);

      connectionReturns({ status: 'awaiting_scan', phone: '', qr: 'code-1' });
      await vi.advanceTimersByTimeAsync(SLOW_POLL);
      expect(wrapper.find('img').attributes('src')).toContain('code-1');
      expect(wrapper.find('[data-conexao="nao-deu"]').exists()).toBe(false);
    });

    it('o membro pede, e a caixa já estava conectada: mostra, sem dizer que falhou', async () => {
      connectionReturns({ status: 'unknown', phone: '' });
      const wrapper = mountPage();
      await flushPromises();
      WahaInboxAPI.reconnect.mockRejectedValue({
        response: { data: { error: 'already_connected' } },
      });
      connectionReturns({ status: 'connected', connected: true, phone: '' });
      await wrapper.get('button').trigger('click');
      await flushPromises();

      expect(wrapper.text()).toContain(`${KEY}.CONNECTED_HELP`);
      expect(wrapper.text()).not.toContain(`${TELA}.NAO_DEU`);
    });

    it('com o estado à vista, o pedido é o de sempre', async () => {
      connectionReturns({ status: 'failed', phone: '', qr: null });
      const wrapper = mountPage();
      await flushPromises();
      WahaInboxAPI.reconnect.mockResolvedValue({});
      await wrapper.get('button').trigger('click');
      await flushPromises();

      expect(WahaInboxAPI.reconnect).toHaveBeenCalledWith(7);
    });

    it('voltou: comemora e leva às conversas da caixa', async () => {
      const wrapper = await voltaDepoisDeCair({ inbox: FORA });

      expect(wrapper.find('[data-conexao="pronto"]').text()).toContain(
        `${TELA}.PRONTO_AJUDA`
      );
      await wrapper.get('button').trigger('click');
      expect(push).toHaveBeenCalledWith({
        name: 'inbox_dashboard',
        params: { accountId: '1', inbox_id: 7 },
      });
    });

    it('caixa nunca vista conectada: não fala em reconectar nem no que chegou', async () => {
      const inbox = { ...FORA, waha_desconectada_desde: null };
      connectionReturns({ status: 'disconnected', phone: '', qr: null });
      const wrapper = mountPage({ inbox });
      await flushPromises();
      expect(wrapper.text()).toContain(
        'CONVERSA_CANAL.WHATSAPP_CAIU.NAO_CONECTADO'
      );

      const volta = await voltaDepoisDeCair({ inbox });
      expect(volta.text()).toContain(`${TELA}.PRONTO_PRIMEIRA`);
      expect(volta.text()).not.toContain(`${TELA}.PRONTO_AJUDA`);
    });

    it('conectou outro número: só avisa, sem comemorar', async () => {
      const wrapper = await voltaDepoisDeCair(
        { inbox: FORA },
        {
          phone: '5511900000099',
          wrong_phone: true,
          inbox_phone: '5511900000003',
        }
      );

      expect(wrapper.find('[data-conexao="outro-numero"]').exists()).toBe(true);
      expect(wrapper.find('[data-conexao="pronto"]').exists()).toBe(false);
      expect(WahaInboxAPI.reconnect).not.toHaveBeenCalled();
    });

    it('outro número pela tela do convite: "Conectar o celular certo" volta a consultar até o QR Code aparecer', async () => {
      const api = {
        connection: vi.fn().mockResolvedValue({
          data: {
            status: 'connected',
            connected: true,
            phone: '5511900000099',
            wrong_phone: true,
            inbox_phone: '5511900000003',
          },
        }),
        reconnect: vi.fn().mockResolvedValue({ data: {} }),
      };
      const wrapper = mountPage({ inbox: FORA, api });
      await flushPromises();
      api.connection.mockResolvedValue({
        data: { status: 'connecting', phone: '', qr: null },
      });
      await wrapper.get('button').trigger('click');
      await flushPromises();
      expect(api.reconnect).toHaveBeenCalledWith(7);

      api.connection.mockResolvedValue({
        data: { status: 'awaiting_scan', phone: '', qr: 'code-9' },
      });
      await vi.advanceTimersByTimeAsync(3000);
      expect(wrapper.find('img').attributes('src')).toContain('code-9');
    });

    it('celular errado: diz que não é o da caixa e mostra outro QR Code', async () => {
      connectionReturns({
        status: 'disconnected',
        phone: '5511900000003',
        qr: null,
        wrong_phone: true,
      });
      WahaInboxAPI.reconnect.mockResolvedValue({ data: {} });
      const wrapper = mountPage({ inbox: FORA });
      await flushPromises();

      expect(wrapper.find('[data-conexao="celular-errado"]').text()).toContain(
        `${TELA}.ERRADO`
      );
      connectionReturns({
        status: 'awaiting_scan',
        phone: '',
        qr: 'code-2',
        wrong_phone: false,
      });
      await wrapper.get('button').trigger('click');
      await flushPromises();

      expect(WahaInboxAPI.reconnect).toHaveBeenCalledWith(7);
      expect(wrapper.find('[data-conexao="celular-errado"]').exists()).toBe(
        false
      );
      expect(wrapper.find('img').attributes('src')).toContain('code-2');
    });

    it('não deu para mostrar o QR Code: tenta de novo sozinha, depois a cada minuto, e deixa tentar agora', async () => {
      connectionReturns({ status: 'disconnected', phone: '', qr: null });
      WahaInboxAPI.reconnect.mockRejectedValue(new Error('422'));
      const wrapper = mountPage({ inbox: FORA });
      await flushPromises();
      await wrapper.get('button').trigger('click');
      await vi.advanceTimersByTimeAsync(5 * 1000);

      expect(wrapper.get('[data-conexao="nao-deu"]').text()).toContain(
        `${TELA}.NAO_DEU_AJUDA`
      );
      await vi.advanceTimersByTimeAsync(60 * 1000);
      expect(WahaInboxAPI.reconnect).toHaveBeenCalledTimes(3);

      await wrapper.get('button').trigger('click');
      await flushPromises();
      expect(WahaInboxAPI.reconnect).toHaveBeenCalledTimes(4);
    });

    it.each([
      [
        'ao abrir',
        () => connectionReturns({ status: 'blocked', phone: null, qr: null }),
      ],
      [
        'ao tocar no botão',
        () => {
          connectionReturns({ status: 'disconnected', phone: '', qr: null });
          WahaInboxAPI.reconnect.mockRejectedValue({
            response: { data: { error: 'connector_mismatch' } },
          });
        },
      ],
      [
        'ao tocar no botão sem ver a conexão',
        () => {
          connectionReturns({ status: 'unknown', phone: '', qr: null });
          WahaInboxAPI.reconnect.mockRejectedValue({
            response: { data: { error: 'connector_mismatch' } },
          });
        },
      ],
    ])(
      '#3349: a configuração da caixa não confere %s: diz o que fazer, sem botão, e para de consultar',
      async (_, responde) => {
        responde();
        const wrapper = mountPage({ inbox: FORA });
        await flushPromises();
        const botao = wrapper.find('button');
        if (botao.exists()) await botao.trigger('click');
        await flushPromises();

        expect(wrapper.get('[data-conexao="nao-confere"]').text()).toContain(
          `${TELA}.NAO_CONFERE_AJUDA`
        );
        expect(acoes(wrapper)).toHaveLength(0);
        expect(pedeAjuda(wrapper)).toBe(true);
        expect(wrapper.text()).not.toContain(`${TELA}.NAO_DEU`);

        const consultas = WahaInboxAPI.connection.mock.calls.length;
        await vi.advanceTimersByTimeAsync(60 * 1000);
        expect(WahaInboxAPI.connection).toHaveBeenCalledTimes(consultas);
      }
    );

    it('preparando sem sair do lugar: recomeça sozinha; na segunda vez, diz que já recomeçou e dá o botão (#3407)', async () => {
      connectionReturns({ status: 'connecting', phone: '', qr: null });
      WahaInboxAPI.reconnect.mockResolvedValue({ data: {} });
      const wrapper = mountPage({ inbox: FORA });
      await flushPromises();
      await vi.advanceTimersByTimeAsync(80 * 1000);
      expect(wrapper.text()).toContain(`${TELA}.PREPARANDO_AJUDA`);
      expect(acoes(wrapper)).toHaveLength(0);

      await vi.advanceTimersByTimeAsync(12 * 1000);
      expect(WahaInboxAPI.reconnect).toHaveBeenCalledTimes(1);
      expect(wrapper.text()).toContain(`${TELA}.PREPARANDO_AJUDA`);
      expect(acoes(wrapper)).toHaveLength(0);

      await vi.advanceTimersByTimeAsync(92 * 1000);
      expect(WahaInboxAPI.reconnect).toHaveBeenCalledTimes(2);
      // Sem o código para oferecer, a tela diz que já pediu outro QR Code sozinha e dá o botão.
      expect(wrapper.get('[data-conexao="qr-demorando"]').text()).toContain(
        `${TELA}.QR_DEMORANDO_AJUDA`
      );
      await wrapper.get('button').trigger('click');
      await flushPromises();
      expect(WahaInboxAPI.reconnect).toHaveBeenLastCalledWith(7);
      expect(WahaInboxAPI.reconnect).toHaveBeenCalledTimes(3);
    });

    it('saiu da tela antes de o pedido responder: não fica consultando', async () => {
      connectionReturns({ status: 'disconnected', phone: '', qr: null });
      let responder;
      WahaInboxAPI.reconnect.mockReturnValue(
        new Promise(resolve => {
          responder = resolve;
        })
      );
      const wrapper = mountPage({ inbox: FORA });
      await flushPromises();
      await wrapper.get('button').trigger('click');
      wrapper.unmount();
      responder({ data: {} });
      await flushPromises();
      const consultas = WahaInboxAPI.connection.mock.calls.length;

      await vi.advanceTimersByTimeAsync(30 * 1000);
      expect(WahaInboxAPI.connection).toHaveBeenCalledTimes(consultas);
    });

    it('código lido: tira o QR Code da tela enquanto termina de conectar', async () => {
      connectionReturns({ status: 'awaiting_scan', phone: '', qr: 'code-1' });
      const wrapper = mountPage({ inbox: FORA });
      await flushPromises();
      connectionReturns({ status: 'connecting', phone: '', qr: null });
      await vi.advanceTimersByTimeAsync(3000);

      expect(wrapper.text()).toContain(`${TELA}.CONECTANDO_AJUDA`);
      expect(wrapper.find('img').exists()).toBe(false);

      await vi.advanceTimersByTimeAsync(92 * 1000);
      expect(wrapper.text()).toContain(`${TELA}.DEMORANDO_AJUDA`);
      expect(wrapper.get('button').text()).toBe(`${TELA}.RECOMECAR`);
      // Com o código já lido, recomeçar desfaria a leitura: só a pessoa decide.
      expect(WahaInboxAPI.reconnect).not.toHaveBeenCalled();
    });

    it('com a API do convite ou do membro, usa a dela e para de consultar quando conecta', async () => {
      const api = {
        connection: vi.fn().mockResolvedValue({
          data: { status: 'connected', connected: true, phone: '' },
        }),
        reconnect: vi.fn(),
      };
      mountPage({ inbox: FORA, api });
      await flushPromises();
      await vi.advanceTimersByTimeAsync(9000);

      expect(api.connection).toHaveBeenCalledTimes(1);
      expect(WahaInboxAPI.connection).not.toHaveBeenCalled();
    });
  });

  // #3326: só o motor que declara a função a mostra. Nos três caminhos, a consulta é a mesma, e não fala com o motor.
  describe('trazer as conversas do período desconectado', () => {
    const LIGADA = { status: 'connected', connected: true, phone: null };
    const abrir = async (caminho, resposta) => {
      connectionReturns(LIGADA);
      const api = {
        connection: vi.fn().mockResolvedValue({ data: LIGADA }),
        reconnect: vi.fn(),
      };
      WahaInboxAPI.trazida.mockImplementation(resposta);
      const wrapper = mountPage(caminho === 'gestor' ? {} : { api });
      await flushPromises();
      return wrapper;
    };
    const semFuncao = async () => ({ data: { disponivel: false } });
    const falha = async () => {
      throw new Error('sem resposta');
    };
    const comFuncao = async () => ({
      data: { disponivel: true, queda: null, trazida: null },
    });

    it.each(['gestor', 'convite ou membro'])(
      '%s: sem a função, ou sem resposta, a aba é a de hoje',
      async caminho => {
        const telas = [
          await abrir(caminho, semFuncao),
          await abrir(caminho, falha),
        ];
        telas.forEach(wrapper => {
          expect(wrapper.text()).toContain(`${KEY}.CONNECTED_HELP`);
          expect(wrapper.text()).not.toContain('TRAZER_CONVERSAS');
          expect(wrapper.find('button').exists()).toBe(false);
        });
        expect(telas[0].html()).toBe(telas[1].html());
      }
    );

    it.each(['gestor', 'convite ou membro'])(
      '%s: com a função, a seção aparece embaixo da aba de hoje',
      async caminho => {
        const wrapper = await abrir(caminho, comFuncao);
        expect(wrapper.text()).toContain(`${KEY}.CONNECTED_HELP`);
        expect(wrapper.find('[data-trazer="secao"]').exists()).toBe(true);
        expect(WahaInboxAPI.trazida).toHaveBeenCalledWith(7);
      }
    );

    it('o motor não responde no meio da escolha: a pessoa continua nela; caiu de verdade: sai', async () => {
      const wrapper = await abrir('gestor', comFuncao);
      await wrapper.get('[data-trazer="secao"] button').trigger('click');
      expect(wrapper.find('[data-trazer="escolha"]').exists()).toBe(true);

      connectionReturns({ status: 'unknown', connected: false });
      await vi.advanceTimersByTimeAsync(SLOW_POLL);
      expect(wrapper.find('[data-trazer="escolha"]').exists()).toBe(true);

      connectionReturns({ status: 'disconnected', phone: '', qr: null });
      await vi.advanceTimersByTimeAsync(SLOW_POLL);
      expect(wrapper.find('[data-trazer]').exists()).toBe(false);

      // A escolha acabou: sem resposta, a tela é a de hoje.
      connectionReturns({ status: 'unknown', connected: false });
      await vi.advanceTimersByTimeAsync(SLOW_POLL);
      expect(wrapper.find('[data-trazer]').exists()).toBe(false);
    });

    it('caixa fora do ar, ou conectada em outro número: nem consulta', async () => {
      connectionReturns({ status: 'disconnected', phone: '', qr: null });
      mountPage();
      await flushPromises();
      connectionReturns({ ...LIGADA, wrong_phone: true });
      mountPage();
      await flushPromises();
      expect(WahaInboxAPI.trazida).not.toHaveBeenCalled();
    });
  });
  describe('#3407: conectar sem beco sem saída', () => {
    const CAIXA = {
      id: 7,
      name: 'Comercial',
      waha_phone_number: '+5511900000003',
    };
    const apiCom = data => ({
      connection: vi.fn().mockResolvedValue({ data }),
      reconnect: vi.fn().mockResolvedValue({ data: {} }),
      requestCode: vi.fn(),
    });
    const botao = (wrapper, chave) =>
      wrapper.findAll('button').find(b => b.text() === `${TELA}.${chave}`);

    it('motor sem resposta ao toque: diz que é do nosso lado, tenta sozinha a cada minuto e, depois de 10 min, oferece ajuda', async () => {
      connectionReturns({ status: 'disconnected', phone: '', qr: null });
      WahaInboxAPI.reconnect.mockRejectedValue({
        response: { status: 503, data: { error: 'engine_unavailable' } },
      });
      const wrapper = mountPage({ inbox: CAIXA });
      await flushPromises();
      await wrapper.get('button').trigger('click');
      await flushPromises();

      const painel = () => wrapper.get('[data-conexao="motor-fora"]');
      expect(painel().text()).toContain(`${TELA}.MOTOR_FORA_AJUDA`);
      expect(acoes(wrapper)).toHaveLength(0);
      expect(pedeAjuda(wrapper)).toBe(false);

      await vi.advanceTimersByTimeAsync(60 * 1000);
      expect(WahaInboxAPI.reconnect).toHaveBeenCalledTimes(2);
      expect(WahaInboxAPI.reconnect).toHaveBeenLastCalledWith(7, {
        onlyIfOut: true,
      });

      await vi.advanceTimersByTimeAsync(10 * 60 * 1000);
      expect(pedeAjuda(wrapper)).toBe(true);
    });

    it('convite desfeito com a tela aberta: diz quem resolve, leva de volta e para de consultar (E18)', async () => {
      connectionReturns({ status: 'awaiting_scan', phone: '', qr: 'code-1' });
      const wrapper = mountPage({ inbox: CAIXA });
      await flushPromises();
      WahaInboxAPI.connection.mockRejectedValue({ response: { status: 404 } });
      await vi.advanceTimersByTimeAsync(3000);

      expect(wrapper.get('[data-conexao="sem-acesso"]').text()).toContain(
        `${TELA}.SEM_ACESSO_AJUDA`
      );
      const consultas = WahaInboxAPI.connection.mock.calls.length;
      await vi.advanceTimersByTimeAsync(60 * 1000);
      expect(WahaInboxAPI.connection).toHaveBeenCalledTimes(consultas);

      await botao(wrapper, 'VOLTAR').trigger('click');
      expect(push).toHaveBeenCalledWith({
        name: 'home',
        params: { accountId: '1' },
      });
    });

    it.each([
      ['Carla', 'OUTRA_PESSOA'],
      ['', 'OUTRA_PESSOA_SEM_NOME'],
    ])(
      'quem gerencia está conectando (%s): o membro acompanha, sem botão e sem recomeçar por cima (E14)',
      async (nome, chave) => {
        const api = apiCom({
          status: 'connecting',
          phone: '',
          qr: null,
          other_person: nome,
        });
        const wrapper = mountPage({ inbox: CAIXA, api });
        await flushPromises();

        expect(wrapper.get('[data-conexao="outra-pessoa"]').text()).toContain(
          `${TELA}.${chave}`
        );
        await vi.advanceTimersByTimeAsync(200 * 1000);
        expect(api.reconnect).not.toHaveBeenCalled();
        expect(acoes(wrapper)).toHaveLength(0);
      }
    );

    it('a caixa já está sendo refeita por outro toque: acompanha, sem dizer que falhou', async () => {
      connectionReturns({ status: 'disconnected', phone: '', qr: null });
      WahaInboxAPI.reconnect.mockRejectedValue({
        response: { data: { error: 'rebuild_in_progress' } },
      });
      const wrapper = mountPage({ inbox: CAIXA });
      await flushPromises();
      await wrapper.get('button').trigger('click');
      await vi.advanceTimersByTimeAsync(10 * 1000);

      expect(WahaInboxAPI.reconnect).toHaveBeenCalledTimes(1);
      expect(wrapper.find('[data-conexao="nao-deu"]').exists()).toBe(false);
      expect(wrapper.find('[data-conexao="motor-fora"]').exists()).toBe(false);
    });

    it('com o QR Code na tela, oferece o código; o toque mostra o código e os passos, e dá para voltar ao QR (E13)', async () => {
      const api = apiCom({ status: 'awaiting_scan', phone: '', qr: 'code-1' });
      api.requestCode.mockResolvedValue({ data: { code: 'K7QD-2M9X' } });
      const wrapper = mountPage({ inbox: CAIXA, api });
      await flushPromises();

      await botao(wrapper, 'USAR_CODIGO').trigger('click');
      await flushPromises();
      expect(api.requestCode).toHaveBeenCalledWith(7);
      const painel = wrapper.get('[data-conexao="codigo"]');
      expect(painel.text()).toContain('K7QD-2M9X');
      expect(painel.text()).toContain(`${TELA}.CODIGO_PASSO_DIGITAR`);
      expect(wrapper.find('img').exists()).toBe(false);

      await botao(wrapper, 'VOLTAR_AO_QR').trigger('click');
      expect(wrapper.find('img').attributes('src')).toContain('code-1');
    });

    it('o código não saiu: diz o que fazer, e o QR Code continua na tela', async () => {
      const api = apiCom({ status: 'awaiting_scan', phone: '', qr: 'code-1' });
      api.requestCode.mockRejectedValue({
        response: { data: { error: 'code_failed' } },
      });
      const wrapper = mountPage({ inbox: CAIXA, api });
      await flushPromises();
      await botao(wrapper, 'USAR_CODIGO').trigger('click');
      await flushPromises();

      expect(wrapper.text()).toContain(`${TELA}.CODIGO_NAO_DEU`);
      expect(wrapper.find('img').attributes('src')).toContain('code-1');
      expect(botao(wrapper, 'USAR_CODIGO')).toBeUndefined();
    });

    it('não deu, e depois a caixa conectou por outro caminho: a tentativa sozinha para e não desfaz a conexão', async () => {
      connectionReturns({ status: 'disconnected', phone: '', qr: null });
      WahaInboxAPI.reconnect.mockRejectedValue(new Error('422'));
      const wrapper = mountPage({ inbox: CAIXA });
      await flushPromises();
      await wrapper.get('button').trigger('click');
      await vi.advanceTimersByTimeAsync(5 * 1000);
      expect(wrapper.find('[data-conexao="nao-deu"]').exists()).toBe(true);

      connectionReturns({ status: 'connected', connected: true, phone: '' });
      await vi.advanceTimersByTimeAsync(12 * 1000);
      const pedidos = WahaInboxAPI.reconnect.mock.calls.length;
      await vi.advanceTimersByTimeAsync(3 * 60 * 1000);
      expect(WahaInboxAPI.reconnect).toHaveBeenCalledTimes(pedidos);
      expect(wrapper.find('[data-conexao="pronto"]').exists()).toBe(true);
    });

    it('um membro está conectando: quem gerencia vê quem é e a tela não recomeça por cima (E14)', async () => {
      connectionReturns({
        status: 'connecting',
        phone: '',
        qr: null,
        other_person: 'Bruno',
      });
      const wrapper = mountPage({ inbox: CAIXA });
      await flushPromises();

      expect(wrapper.get('[data-conexao="outra-pessoa"]').text()).toContain(
        `${TELA}.OUTRA_PESSOA`
      );
      await vi.advanceTimersByTimeAsync(200 * 1000);
      expect(WahaInboxAPI.reconnect).not.toHaveBeenCalled();
    });

    it('perdeu a permissão com a tela aberta (401): diz que não tem mais acesso', async () => {
      connectionReturns({ status: 'disconnected', phone: '', qr: null });
      const wrapper = mountPage({ inbox: CAIXA });
      await flushPromises();
      WahaInboxAPI.connection.mockRejectedValue({ response: { status: 401 } });
      await vi.advanceTimersByTimeAsync(12 * 1000);

      expect(wrapper.find('[data-conexao="sem-acesso"]').exists()).toBe(true);
    });

    it('o QR Code não chega em 20 segundos: oferece o código no lugar (E13)', async () => {
      const api = apiCom({ status: 'awaiting_scan', phone: '', qr: null });
      api.requestCode.mockResolvedValue({ data: { code: 'K7QD-2M9X' } });
      const wrapper = mountPage({ inbox: CAIXA, api });
      await flushPromises();
      expect(wrapper.find('[data-conexao="qr-demorando"]').exists()).toBe(
        false
      );

      await vi.advanceTimersByTimeAsync(21 * 1000);
      expect(wrapper.get('[data-conexao="qr-demorando"]').text()).toContain(
        `${TELA}.QR_DEMORANDO_CODIGO`
      );
      await botao(wrapper, 'USAR_CODIGO').trigger('click');
      await flushPromises();
      expect(wrapper.get('[data-conexao="codigo"]').text()).toContain(
        'K7QD-2M9X'
      );
    });
  });
  // #3407 frente D: só a nossa equipe libera o número. "Pedir ajuda" abre o e-mail da pessoa, e a tela continua conferindo.
  describe('#3407 frente D: o número que só a nossa equipe libera', () => {
    const bloqueada = reason =>
      connectionReturns({ status: 'blocked', phone: null, qr: null, reason });
    const COMERCIAL = {
      id: 7,
      name: 'Comercial',
      waha_phone_number: '5511900000001',
    };
    const pedirAjuda = wrapper =>
      wrapper.get('[data-pedir-ajuda]').trigger('click');

    it.each(['other_account', 'outside'])(
      '%s: a tela continua conferindo e mostra o QR Code quando o número for liberado',
      async reason => {
        globalConfig = { whatsappConnectionHelpEmail: 'equipe@exemplo.test' };
        bloqueada(reason);
        const wrapper = mountPage({ inbox: COMERCIAL });
        await flushPromises();
        expect(wrapper.text()).toContain(`${TELA}.CONFERE_SOZINHA`);

        connectionReturns({ status: 'awaiting_scan', phone: '', qr: 'code-1' });
        await vi.advanceTimersByTimeAsync(SLOW_POLL);
        expect(wrapper.find('img').attributes('src')).toContain('code-1');
      }
    );

    it('número em outra conta: "Já apaguei" continua, e "Pedir ajuda" abre o e-mail com a caixa e o número', async () => {
      globalConfig = { whatsappConnectionHelpEmail: 'equipe@exemplo.test' };
      window.open = vi.fn();
      bloqueada('other_account');
      const wrapper = mountPage({ inbox: COMERCIAL });
      await flushPromises();

      expect(wrapper.text()).toContain(`${TELA}.JA_APAGUEI`);
      expect(wrapper.get('[data-endereco]').text()).toBe('equipe@exemplo.test');
      await pedirAjuda(wrapper);
      const [url] = window.open.mock.calls[0];
      expect(url.startsWith('mailto:equipe@exemplo.test?subject=')).toBe(true);
      expect(push).not.toHaveBeenCalled();
    });

    it.each([
      ['parada', { status: 'disconnected', phone: '', qr: null }],
      [
        'sumida',
        { status: 'disconnected', phone: '', qr: null, session_missing: true },
      ],
    ])(
      'liberado, a sessão %s: a tela pede o QR Code sozinha, como prometeu',
      async (_caso, liberada) => {
        bloqueada('outside');
        WahaInboxAPI.reconnect.mockResolvedValue({ data: {} });
        const wrapper = mountPage({ inbox: COMERCIAL });
        await flushPromises();

        connectionReturns(liberada);
        await vi.advanceTimersByTimeAsync(SLOW_POLL);
        expect(WahaInboxAPI.reconnect).toHaveBeenCalledTimes(1);

        connectionReturns({ status: 'awaiting_scan', phone: '', qr: 'code-2' });
        await vi.advanceTimersByTimeAsync(SLOW_POLL);
        expect(wrapper.find('img').attributes('src')).toContain('code-2');
      }
    );

    it('esperando a equipe, um soluço na consulta não tira a pessoa do passo', async () => {
      globalConfig = { whatsappConnectionHelpEmail: 'equipe@exemplo.test' };
      window.open = vi.fn();
      bloqueada('outside');
      const wrapper = mountPage({ inbox: COMERCIAL });
      await flushPromises();
      await pedirAjuda(wrapper);
      await flushPromises();

      WahaInboxAPI.connection.mockRejectedValueOnce({
        response: { status: 503 },
      });
      await vi.advanceTimersByTimeAsync(SLOW_POLL);
      connectionReturns({ status: 'unknown', phone: '', qr: null });
      await vi.advanceTimersByTimeAsync(SLOW_POLL);

      expect(wrapper.find('[data-conexao="numero-outside"]').exists()).toBe(
        true
      );
      expect(
        wrapper.get('[data-endereco-da-equipe]').attributes('data-tocou')
      ).toBe('true');
    });

    it('tela do convite: o número vem com a resposta da conexão e chega ao pedido de ajuda', async () => {
      globalConfig = { whatsappConnectionHelpEmail: 'equipe@exemplo.test' };
      window.open = vi.fn();
      const api = {
        connection: vi.fn().mockResolvedValue({
          data: {
            status: 'blocked',
            reason: 'outside',
            inbox_phone: '+5511900000001',
          },
        }),
        reconnect: vi.fn(),
        requestCode: vi.fn(),
      };
      const wrapper = mountPage({ api, inbox: { id: 7, name: 'Comercial' } });
      await flushPromises();

      expect(
        wrapper.findComponent({ name: 'PedirAjudaPorEmail' }).props('numero')
      ).toBe('+5511900000001');
    });

    it('sem o endereço da equipe nesta instalação: "Pedir ajuda" abre a Central de Ajuda', async () => {
      bloqueada('outside');
      const wrapper = mountPage({ inbox: COMERCIAL });
      await flushPromises();

      expect(wrapper.find('[data-endereco-da-equipe]').exists()).toBe(false);
      // Ninguém recebe e-mail: a tela não promete resposta da equipe.
      expect(wrapper.text()).not.toContain(`${TELA}.CONFERE_SOZINHA`);
      await pedirAjuda(wrapper);
      expect(push).toHaveBeenCalledWith({
        name: 'central_de_ajuda',
        params: { accountId: '1' },
      });
    });
  });

  // #3419: o WhatsApp bloqueou o número. QR Code não resolve: a tela explica e, para quem pode, oferece outro número.
  describe('número bloqueado pelo WhatsApp', () => {
    const BLOQUEIO = 'CONVERSA_CANAL.WHATSAPP_BLOQUEADO';
    const CAIXA = {
      id: 7,
      name: 'Comercial',
      waha_phone_number: '+5511900000003',
      waha_desconectada: true,
      waha_desconectada_desde: 1796230000,
    };
    const BANIDA = {
      status: 'banned',
      connected: false,
      phone: null,
      qr: null,
      inbox_phone: '5511900000003',
      banned_until: Math.floor(Date.now() / 1000) + 4 * 60 * 60,
      ban_cause: 'blocked_by_users',
      can_change_number: true,
      number_released: false,
    };
    const botao = (wrapper, chave) =>
      wrapper
        .findAll('button')
        .find(b => b.text().split('|')[0] === `${BLOQUEIO}.${chave}`);

    const lerComOutroNumero = async () => {
      connectionReturns(BANIDA);
      WahaInboxAPI.reconnect.mockResolvedValue({
        data: { status: 'connecting' },
      });
      const wrapper = mountPage({ inbox: CAIXA });
      await flushPromises();
      await botao(wrapper, 'OUTRO_NUMERO').trigger('click');
      connectionReturns({ status: 'awaiting_scan', phone: '', qr: 'outro-1' });
      await botao(wrapper, 'CONFIRMAR').trigger('click');
      await flushPromises();
      return wrapper;
    };

    it('explica o bloqueio sem QR Code nem tentativa sozinha', async () => {
      connectionReturns(BANIDA);
      const wrapper = mountPage({ inbox: CAIXA });
      await flushPromises();

      expect(wrapper.find('[data-conexao="bloqueada"]').exists()).toBe(true);
      expect(wrapper.text()).toContain(`${BLOQUEIO}.MOTIVO`);
      expect(wrapper.find('img').exists()).toBe(false);
      await vi.advanceTimersByTimeAsync(SLOW_POLL);
      expect(WahaInboxAPI.reconnect).not.toHaveBeenCalled();
    });

    it('outro número: pede o QR Code avisando o servidor e mostra para qual celular', async () => {
      const wrapper = await lerComOutroNumero();

      expect(WahaInboxAPI.reconnect).toHaveBeenCalledWith(7, {
        otherNumber: true,
      });
      expect(wrapper.find('img').attributes('src')).toContain('outro-1');
      expect(wrapper.text()).toContain(`${BLOQUEIO}.APONTE_OUTRO`);
      expect(wrapper.text()).toContain(`${BLOQUEIO}.NO_CELULAR_OUTRO`);
    });

    it('desistiu antes de ler: avisa o servidor e volta ao bloqueio, que diz que o antigo não volta sozinho', async () => {
      const wrapper = await lerComOutroNumero();
      connectionReturns({ ...BANIDA, number_released: true });
      await botao(wrapper, 'DESISTIR').trigger('click');
      await flushPromises();

      expect(WahaInboxAPI.reconnect).toHaveBeenLastCalledWith(7, {
        cancelOtherNumber: true,
      });
      expect(wrapper.find('[data-bloqueio="depois"]').text()).toContain(
        `${BLOQUEIO}.SAIU_COM_PRAZO`
      );
    });

    it('recarregou lendo o QR Code do outro número: a tela continua dizendo que é o outro celular', async () => {
      connectionReturns({
        status: 'awaiting_scan',
        phone: '',
        qr: 'outro-1',
        other_number: true,
        inbox_phone: '5511900000003',
      });
      const wrapper = mountPage({ inbox: CAIXA });
      await flushPromises();

      expect(wrapper.text()).toContain(`${BLOQUEIO}.APONTE_OUTRO`);
      expect(botao(wrapper, 'DESISTIR')).toBeDefined();
    });

    it('o pedido de desistir não chegou: a tela continua no QR Code do outro número', async () => {
      const wrapper = await lerComOutroNumero();
      WahaInboxAPI.reconnect.mockRejectedValueOnce(new Error('rede'));
      await botao(wrapper, 'DESISTIR').trigger('click');
      await flushPromises();

      expect(wrapper.text()).toContain(`${BLOQUEIO}.APONTE_OUTRO`);
    });

    const lerComOProprioNumero = async () => {
      connectionReturns({
        ...BANIDA,
        banned_until: null,
        number_released: true,
      });
      WahaInboxAPI.reconnect.mockResolvedValue({
        data: { status: 'connecting' },
      });
      const wrapper = mountPage({ inbox: CAIXA });
      await flushPromises();
      connectionReturns({ status: 'awaiting_scan', phone: '', qr: 'mesmo-1' });
      await botao(wrapper, 'CONECTAR_ANTIGO').trigger('click');
      await flushPromises();
      return wrapper;
    };

    it('desistiu do outro número, sem prazo: dá para ler o QR Code com o próprio número de novo', async () => {
      const wrapper = await lerComOProprioNumero();

      expect(WahaInboxAPI.reconnect).toHaveBeenCalledWith(7, {
        sameNumber: true,
      });
      expect(wrapper.text()).not.toContain(`${BLOQUEIO}.APONTE_OUTRO`);
    });

    it('recarregou lendo o QR Code do próprio número: o Voltar continua lá', async () => {
      connectionReturns({
        status: 'awaiting_scan',
        phone: '',
        qr: 'mesmo-1',
        same_number: true,
        inbox_phone: '5511900000003',
      });
      const wrapper = mountPage({ inbox: CAIXA });
      await flushPromises();

      expect(botao(wrapper, 'CANCELAR')).toBeDefined();
      expect(wrapper.text()).not.toContain(`${BLOQUEIO}.APONTE_OUTRO`);
    });

    it('no QR Code do próprio número, dá para voltar à explicação do bloqueio', async () => {
      const wrapper = await lerComOProprioNumero();
      connectionReturns({
        ...BANIDA,
        banned_until: null,
        number_released: true,
      });
      await botao(wrapper, 'CANCELAR').trigger('click');
      await flushPromises();

      expect(WahaInboxAPI.reconnect).toHaveBeenLastCalledWith(7, {
        cancelOtherNumber: true,
      });
      expect(wrapper.find('[data-bloqueio="depois"]').text()).toContain(
        `${BLOQUEIO}.SAIU_SEM_PRAZO`
      );
    });

    it('o outro número leu o QR Code: diz que a caixa passou a usá-lo', async () => {
      const wrapper = await lerComOutroNumero();
      connectionReturns({
        status: 'connected',
        connected: true,
        phone: '5511900000007',
        wrong_phone: true,
        inbox_phone: '5511900000003',
      });
      await vi.advanceTimersByTimeAsync(SLOW_POLL);
      // A consulta seguinte ainda diz que é outro número: a tela não volta ao aviso.
      await vi.advanceTimersByTimeAsync(SLOW_POLL);

      const pronto = wrapper.find('[data-conexao="pronto"]');
      expect(pronto.text()).toContain(`${BLOQUEIO}.PRONTO_OUTRO`);
      expect(pronto.text()).toContain(`${BLOQUEIO}.PRONTO_OUTRO_AJUDA`);
    });

    it('o bloqueio acabou com a tela aberta: o "Pronto" fala do bloqueio', async () => {
      connectionReturns(BANIDA);
      const wrapper = mountPage({ inbox: CAIXA });
      await flushPromises();
      connectionReturns({
        status: 'connected',
        connected: true,
        phone: '5511900000003',
      });
      await vi.advanceTimersByTimeAsync(SLOW_POLL);

      const pronto = wrapper.find('[data-conexao="pronto"]');
      expect(pronto.text()).toContain(`${BLOQUEIO}.PRONTO_TITULO`);
    });

    it('quem não pode trocar o número vê a quem pedir, sem o botão', async () => {
      connectionReturns({
        ...BANIDA,
        can_change_number: false,
        ask_names: ['Carla'],
      });
      const wrapper = mountPage({ inbox: CAIXA });
      await flushPromises();

      expect(botao(wrapper, 'OUTRO_NUMERO')).toBeUndefined();
      expect(wrapper.text()).toContain(`${BLOQUEIO}.PECA_PARA`);
    });

    it('problema do nosso lado: explica, sem botão nem QR Code', async () => {
      connectionReturns({ status: 'engine_issue', phone: null, qr: null });
      const wrapper = mountPage({ inbox: CAIXA });
      await flushPromises();

      expect(wrapper.find('[data-conexao="nosso-lado"]').exists()).toBe(true);
      expect(wrapper.text()).toContain(`${BLOQUEIO}.NOSSO_LADO.TITULO`);
      expect(acoes(wrapper)).toHaveLength(0);
      expect(pedeAjuda(wrapper)).toBe(true);
      expect(wrapper.find('img').exists()).toBe(false);
    });

    // #3451: a caixa existe e a conexão espera o IP próprio do número.
    it('preparando a conexão: explica, sem botão nem QR Code', async () => {
      connectionReturns({ status: 'preparing', phone: null, qr: null });
      const wrapper = mountPage({ inbox: CAIXA });
      await flushPromises();

      expect(wrapper.find('[data-conexao="preparando"]').exists()).toBe(true);
      expect(wrapper.text()).toContain(
        'INBOX_MGMT.WAHA_CONNECTION.WAITING_IP.TITLE'
      );
      expect(wrapper.text()).toContain(
        'INBOX_MGMT.WAHA_CONNECTION.WAITING_IP.TEAM'
      );
      expect(acoes(wrapper)).toHaveLength(0);
      expect(pedeAjuda(wrapper)).toBe(true);
      expect(wrapper.find('img').exists()).toBe(false);
    });
  });
});
