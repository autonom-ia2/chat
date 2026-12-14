// #3776 — a moldura nova da tela do canal (CascaDoCanal) não pode soltar nada de quem só vê (#3669, #3790/#3791):
// - o que a pessoa usa para andar (voltar, trocar de parte, menu, Ver as conversas) fica fora de qualquer fieldset;
// - a página de voz da Twilio continua dentro do fieldset travado;
// - "Depois de 24 horas" e "Ligações" da Meta continuam fora do fieldset da página: cada uma trava sozinha;
// - quem pode mudar não recebe trava nenhuma.
import { shallowMount, flushPromises } from '@vue/test-utils';
import { createStore } from 'vuex';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import WhatsappHybridAPI from 'dashboard/api/whatsappHybrid';
import InboxHealthAPI from 'dashboard/api/inboxHealth';
import Settings from '../../Settings.vue';

let rota = { params: {} };
vi.mock('vue-router', async original => ({
  ...(await original()),
  useRoute: () => rota,
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
}));
vi.mock('dashboard/api/whatsappHybrid', () => ({
  default: { show: vi.fn().mockResolvedValue({ data: {} }) },
}));
vi.mock('dashboard/api/inboxHealth', () => ({
  default: { getHealthStatus: vi.fn().mockResolvedValue({ data: {} }) },
}));

const TWILIO_COM_VOZ = {
  id: 7,
  name: 'Linha da loja',
  channel_type: 'Channel::TwilioSms',
  medium: 'sms',
  phone_number: '+5511999990000',
  selected_feature_flags: [],
};
const META = {
  id: 7,
  name: 'WhatsApp da loja',
  channel_type: 'Channel::Whatsapp',
  provider: 'whatsapp_cloud',
  phone_number: '+5511999990000',
  selected_feature_flags: [],
};

const CELULAR_CAIDO = {
  id: 7,
  name: 'Loja Centro',
  channel_type: 'Channel::Api',
  waha_provider: 'waha',
  waha_desconectada: true,
  phone_number: '+5511999990000',
  selected_feature_flags: [],
};

const ADMIN = {
  id: 2,
  role: 'administrator',
  name: 'Ana Souza',
  email: 'ana@exemplo.test',
};

const montar = async ({
  caixa,
  tab,
  soVer,
  hibrido = false,
  telaNova = true,
  agentes = [],
}) => {
  rota = { params: { accountId: '1', inboxId: '7', tab }, query: {} };
  WhatsappHybridAPI.show.mockResolvedValue({ data: { available: hibrido } });
  InboxHealthAPI.getHealthStatus.mockResolvedValue({ data: {} });
  const flags = [
    FEATURE_FLAGS.CHANNEL_VOICE,
    ...(telaNova ? [FEATURE_FLAGS.CANAL_CONECTADO_NOVO] : []),
  ];
  const papel = soVer ? 'agent' : 'administrator';
  const store = createStore({
    getters: {
      getCurrentAccountId: () => 1,
      getCurrentUserID: () => 1,
      'accounts/getAccount': () => () => ({ id: 1 }),
      getCurrentUser: () => ({
        id: 1,
        accounts: [{ id: 1, role: papel, permissions: [papel] }],
      }),
      getCurrentCustomRoleId: () => null,
      'accounts/isFeatureEnabledonAccount': () => (_conta, flag) =>
        flags.includes(flag),
      'globalConfig/isOnChatwootCloud': () => false,
      'globalConfig/isMetaMessageSendingDisabled': () => false,
      'inboxes/getUIFlags': () => ({ isFetching: false }),
      'portals/allPortals': () => [],
      'inboxes/getInbox': () => () => caixa,
      'inboxes/getInboxes': () => [caixa],
      'inboxes/getInstagramInboxByInstagramId': () => () => null,
      'agents/getAgents': () => agentes,
    },
    actions: {},
  });
  store.dispatch = vi.fn();
  const wrapper = shallowMount(Settings, {
    global: {
      plugins: [store],
      renderStubDefaultSlot: true,
      // A moldura de verdade, para ver onde o menu e o topo ficam em relação ao fieldset da parte.
      stubs: { CascaDoCanal: false },
      mocks: {
        $t: key => key,
        $route: rota,
        $router: { replace: vi.fn(), push: vi.fn() },
      },
    },
  });
  await flushPromises();
  return wrapper;
};

const travado = (wrapper, nome) =>
  Boolean(
    wrapper.findComponent({ name: nome }).element.closest('fieldset[disabled]')
  );

describe('CascaDoCanal com quem só vê', () => {
  it('keeps the navigation outside every fieldset, and the Twilio voice page locked', async () => {
    const wrapper = await montar({
      caixa: TWILIO_COM_VOZ,
      tab: 'ligacoes',
      soVer: true,
    });

    expect(wrapper.find('[data-casca-do-canal]').exists()).toBe(true);
    ['TopoDoCanal', 'TrocarDeParte', 'MenuDasPartes'].forEach(nome => {
      const parte = wrapper.findComponent({ name: nome });
      expect(parte.exists()).toBe(true);
      expect(parte.element.closest('fieldset')).toBeNull();
    });
    expect(
      wrapper.find('[data-voltar-da-coluna]').element.closest('fieldset')
    ).toBeNull();
    expect(travado(wrapper, 'VoiceConfigurationPage')).toBe(true);
  });

  it('does not lock the Twilio voice page for who can change the channel', async () => {
    const wrapper = await montar({
      caixa: TWILIO_COM_VOZ,
      tab: 'ligacoes',
      soVer: false,
    });

    expect(
      wrapper.findComponent({ name: 'VoiceConfigurationPage' }).exists()
    ).toBe(true);
    expect(travado(wrapper, 'VoiceConfigurationPage')).toBe(false);
  });

  it('leaves the Meta calls part out of the page fieldset: it locks itself', async () => {
    const wrapper = await montar({
      caixa: { ...META, coexistencia: false },
      tab: 'ligacoes',
      soVer: true,
    });

    const ligacoes = wrapper.findComponent({ name: 'WhatsappCallingPage' });
    expect(ligacoes.exists()).toBe(true);
    expect(ligacoes.props('telaNova')).toBe(true);
    expect(travado(wrapper, 'WhatsappCallingPage')).toBe(false);
  });

  it('leaves the after 24 hours part out of the page fieldset: it locks itself', async () => {
    const wrapper = await montar({
      caixa: { ...META, coexistencia: true },
      tab: 'depois-de-24-horas',
      soVer: true,
      hibrido: true,
    });

    expect(wrapper.findComponent({ name: 'DepoisDe24Horas' }).exists()).toBe(
      true
    );
    expect(travado(wrapper, 'DepoisDe24Horas')).toBe(false);
    expect(
      wrapper
        .findComponent({ name: 'TrocarDeParte' })
        .element.closest('fieldset')
    ).toBeNull();
  });

  it('gives the slim top to the parts and the full top to the overview', async () => {
    const parte = await montar({
      caixa: TWILIO_COM_VOZ,
      tab: 'ligacoes',
      soVer: true,
    });
    expect(parte.findComponent({ name: 'TopoDoCanal' }).props('enxuto')).toBe(
      true
    );

    const visao = await montar({
      caixa: TWILIO_COM_VOZ,
      tab: 'visao-geral',
      soVer: true,
    });
    expect(visao.findComponent({ name: 'TopoDoCanal' }).props('enxuto')).toBe(
      false
    );
  });

  it('does not repeat whom to ask when the top card already says it', async () => {
    const parte = await montar({
      caixa: CELULAR_CAIDO,
      tab: 'horario',
      soVer: true,
      agentes: [ADMIN],
    });
    expect(parte.findComponent({ name: 'AvisoSoVer' }).props('semQuem')).toBe(
      true
    );
    expect(parte.findComponent({ name: 'CascaDoCanal' }).props('soVer')).toBe(
      true
    );
    // #3850: o "Escrever para" vai junto, para o cartão do topo.
    expect(
      parte.findComponent({ name: 'TopoDoCanal' }).props('pedido')
    ).toMatchObject({ nome: 'Ana' });

    const funcionando = await montar({
      caixa: { ...CELULAR_CAIDO, waha_desconectada: false },
      tab: 'horario',
      soVer: true,
    });
    expect(
      funcionando.findComponent({ name: 'AvisoSoVer' }).props('semQuem')
    ).toBe(false);
    expect(
      funcionando.findComponent({ name: 'CascaDoCanal' }).props('soVer')
    ).toBe(false);
  });

  it('keeps the old tabs screen, without the new frame, when the flag is off', async () => {
    const wrapper = await montar({
      caixa: TWILIO_COM_VOZ,
      tab: 'voice-configuration',
      soVer: false,
      telaNova: false,
    });

    expect(wrapper.find('[data-casca-do-canal]').exists()).toBe(false);
    expect(wrapper.findComponent({ name: 'SettingIntroBanner' }).exists()).toBe(
      true
    );
    expect(wrapper.findComponent({ name: 'TopoDoCanal' }).exists()).toBe(false);
  });
});
