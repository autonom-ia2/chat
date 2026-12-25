import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import PrimeirosPassosAPI from 'dashboard/api/primeirosPassos';
import onboarding from 'dashboard/i18n/locale/pt_BR/onboardingTrail.json';
import PrimeiroDia from '../PrimeiroDia.vue';

const traduzir = (chave, valores = {}) => {
  const achado = chave
    .split('.')
    .reduce((no, parte) => no?.[parte], onboarding);
  if (typeof achado !== 'string') return chave;
  return Object.entries(valores).reduce(
    (texto, [nome, valor]) => texto.split(`{${nome}}`).join(valor),
    achado
  );
};
const ir = vi.fn();
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: traduzir }) }));
vi.mock('vue-router', () => ({
  useRoute: () => ({ meta: {}, params: { accountId: 7 } }),
  useRouter: () => ({
    push: ir,
    resolve: ({ name, params }) => ({
      href: `/${[name, params.inboxId, params.tab].filter(Boolean).join('/')}`,
    }),
  }),
}));
vi.mock('dashboard/api/primeirosPassos', () => ({
  default: { colega: vi.fn() },
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    currentAccount: { value: { name: 'Pneus Sul' } },
    accountScopedRoute: (name, params) => ({ name, params: { ...params } }),
    isCloudFeatureEnabled: () => true,
  }),
}));
vi.mock('dashboard/components/widgets/WootWriter/AudioRecorder.vue', () => ({
  default: { template: '<i />' },
}));

const MARCOS = {
  situacao: 'esperando',
  conversa: { id: 42, nome: 'Marcos', telefone: '+5541988887777', texto: 'Oi' },
};
const EM_DIA = { situacao: 'em_dia' };
const SEM_CANAL = { situacao: 'sem_canal', quem_ajuda: 'Carla', caixa_id: 3 };
const PADRAO = ['push_conversation_assignment'];

describe('PrimeiroDia', () => {
  let wrapper;
  let escolhidos;
  let permissao;
  const caixas = vi.fn();
  const gravar = vi.fn();
  const inscrever = vi.fn();

  const abrir = async inicio => {
    PrimeirosPassosAPI.colega.mockResolvedValue(inicio);
    const store = createStore({
      getters: {
        getCurrentUser: () => ({ name: 'Ana Lima' }),
        'userNotificationSettings/getSelectedPushFlags': () => escolhidos.push,
        'userNotificationSettings/getSelectedEmailFlags': () =>
          escolhidos.email,
      },
      actions: {
        'inboxes/get': caixas,
        'userNotificationSettings/get': () => {},
        'userNotificationSettings/update': gravar,
      },
    });
    wrapper = mount(PrimeiroDia, {
      props: { inicio },
      global: { plugins: [store], mocks: { $t: traduzir } },
    });
    await flushPromises();
  };
  const botoes = () => wrapper.findAll('button').map(b => b.text());
  const tocar = async rotulo => {
    await wrapper
      .findAll('button')
      .find(botao => botao.text().includes(rotulo))
      .trigger('click');
    await flushPromises();
  };
  const passar = async ms => {
    await vi.advanceTimersByTimeAsync(ms);
    await flushPromises();
  };

  beforeEach(() => {
    vi.useFakeTimers();
    [ir, caixas, gravar, inscrever].forEach(espiao => espiao.mockReset());
    escolhidos = { push: [...PADRAO], email: ['email_guide_alert'] };
    permissao = 'granted';
    window.chatwootConfig = { vapidPublicKey: 'x' };
    inscrever.mockResolvedValue({
      endpoint: 'e',
      getKey: () => new Uint8Array(),
    });
    vi.stubGlobal('PushManager', class {});
    vi.stubGlobal('Notification', {
      permission: 'default',
      requestPermission: responder => responder(permissao),
    });
    Object.defineProperty(navigator, 'serviceWorker', {
      configurable: true,
      value: {
        ready: Promise.resolve({ pushManager: { subscribe: inscrever } }),
      },
    });
    vi.spyOn(console, 'error').mockImplementation(() => {});
  });
  afterEach(() => {
    wrapper.unmount();
    vi.useRealTimers();
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
    delete navigator.serviceWorker;
  });

  it('tem cliente esperando: um toque abre a conversa', async () => {
    await abrir(MARCOS);
    expect(wrapper.text()).toContain('Marcos está esperando');
    expect(wrapper.text()).toContain('Este cliente chamou a empresa');
    await tocar('Responder Marcos');
    expect(ir).toHaveBeenCalledWith({
      name: 'inbox_conversation',
      params: { conversation_id: 42 },
    });
    await tocar('Ver as conversas');
    expect(wrapper.emitted('encerrar')).toHaveLength(1);
  });

  it('sem nome e sem texto: diz o que chegou, sem mostrar o número', async () => {
    await abrir({
      ...MARCOS,
      conversa: { id: 42, telefone: '+5541988887777', anexo: 'audio' },
    });
    expect(wrapper.text()).toContain('Um cliente está esperando');
    expect(wrapper.text()).toContain('Mandou um áudio');
    expect(botoes()).toContain('Responder agora');
  });

  it('liga os avisos e soma os de cliente aos que ela já tem', async () => {
    gravar.mockImplementation((_, { selectedPushFlags }) => {
      escolhidos.push = selectedPushFlags;
    });
    await abrir(EM_DIA);
    expect(wrapper.text()).toContain('Nenhum cliente esperando você');
    expect(gravar).not.toHaveBeenCalled();
    await tocar('Ligar avisos');
    expect(gravar.mock.calls[0][1]).toEqual({
      selectedEmailFlags: ['email_guide_alert'],
      selectedPushFlags: [
        ...PADRAO,
        'push_conversation_creation',
        'push_assigned_conversation_new_message',
      ],
    });
  });

  it('não permitiu, ou o navegador falhou: segue sem erro na tela', async () => {
    permissao = 'denied';
    await abrir(EM_DIA);
    await tocar('Ligar avisos');
    expect(wrapper.text()).toContain(
      'Tudo bem. Os clientes também aparecem em Conversas'
    );
    expect(botoes()).not.toContain('Ligar avisos');
    wrapper.unmount();

    permissao = 'granted';
    inscrever.mockRejectedValue(new Error('x'));
    await abrir(EM_DIA);
    await tocar('Ligar avisos');
    expect(wrapper.text()).toContain(
      'Tudo bem. Os clientes também aparecem em Conversas'
    );
    expect(gravar).not.toHaveBeenCalled();
  });

  it('o aparelho não tem avisos: a tela diz oi e mostra as conversas', async () => {
    delete navigator.serviceWorker;
    await abrir(EM_DIA);
    expect(wrapper.text()).toContain(
      '! Os clientes também aparecem em Conversas'
    );
    expect(wrapper.text()).not.toContain('Tudo bem');
    expect(botoes()).toContain('Ver as conversas');
    expect(botoes()).not.toContain('Ligar avisos');
  });

  it('chegou um cliente: a cena muda sozinha', async () => {
    await abrir(EM_DIA);
    PrimeirosPassosAPI.colega.mockResolvedValue(MARCOS);
    await passar(5000);
    expect(wrapper.text()).toContain('Marcos está esperando');
  });

  it('falta liberar: o pedido vai pronto, com o link de quem atende', async () => {
    const abrirJanela = vi.spyOn(window, 'open').mockReturnValue(null);
    await abrir(SEM_CANAL);
    expect(wrapper.text()).toContain('Falta Carla liberar você');
    expect(wrapper.text()).not.toContain('Esperando Carla');
    await tocar('Pedir pelo WhatsApp');
    const endereco = decodeURIComponent(abrirJanela.mock.calls[0][0]);
    expect(endereco).toContain('https://wa.me/?text=Oi, Carla! Já entrei');
    expect(endereco).toContain('/settings_inbox_show/3/quem-atende');
    expect(wrapper.text()).toContain('Esperando Carla');
    // Na tela, só o site; e o Guia não diz que mandou: abrir o WhatsApp não prova.
    expect(wrapper.text()).toContain(`É aqui: ${window.location.host}`);
    expect(wrapper.text()).not.toContain('settings_inbox_show');
    expect(wrapper.text()).toContain('Mandou? Então é só esperar');
    expect(botoes()).toContain('Pedir de novo');

    // Liberaram: segue daqui, com as conversas do canal já a caminho.
    PrimeirosPassosAPI.colega.mockResolvedValue(EM_DIA);
    await passar(5000);
    expect(wrapper.text()).toContain('Nenhum cliente esperando você');
    expect(caixas).toHaveBeenCalledTimes(1);
  });

  it('a empresa não tem WhatsApp, e não se sabe quem ajuda', async () => {
    await abrir({ situacao: 'sem_whatsapp' });
    expect(wrapper.text()).toContain('Falta conectar o WhatsApp da empresa');
    expect(wrapper.text()).toContain('Mande este pedido para quem convidou');
    const abrirJanela = vi.spyOn(window, 'open').mockReturnValue(null);
    await tocar('Pedir pelo WhatsApp');
    expect(decodeURIComponent(abrirJanela.mock.calls[0][0])).toContain(
      '/settings_inbox_new'
    );
    expect(wrapper.text()).toContain('Quando conectarem o WhatsApp');

    // Conectaram: agora falta liberar, e esse pedido ela ainda não fez.
    PrimeirosPassosAPI.colega.mockResolvedValue({ situacao: 'sem_canal' });
    await passar(5000);
    expect(botoes()).toContain('Pedir pelo WhatsApp');
    await tocar('Deixar para depois');
    expect(wrapper.emitted('depois')).toHaveLength(1);
  });
});
