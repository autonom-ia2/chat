import { shallowMount, flushPromises } from '@vue/test-utils';
import { createStore } from 'vuex';
import WhatsappHybridAPI from 'dashboard/api/whatsappHybrid';
import Settings from '../Settings.vue';

vi.mock('dashboard/api/whatsappHybrid', () => ({
  default: { show: vi.fn().mockResolvedValue({ data: {} }) },
}));
vi.mock('dashboard/api/inboxHealth', () => ({
  default: { getHealthStatus: vi.fn().mockResolvedValue({ data: {} }) },
}));

// Caixa de site: a aba de configurações mostra os quatro campos de escolha (Central de Ajuda, posição e tipo do
// balão, tempo de resposta).
const webWidgetInbox = {
  id: 7,
  name: 'Site',
  channel_type: 'Channel::WebWidget',
  reply_time: 'in_a_few_minutes',
  selected_feature_flags: [],
};

const mountSettings = ({
  horarioUnico = false,
  tab,
  porCaixa = false,
  robos = false,
} = {}) => {
  const store = createStore({
    getters: {
      getCurrentAccountId: () => 1,
      'accounts/getAccount': () => () => ({
        id: 1,
        autonomia_agente_ia_por_caixa: porCaixa,
      }),
      getCurrentUser: () => ({ id: 1, accounts: [] }),
      getCurrentCustomRoleId: () => null,
      'accounts/isFeatureEnabledonAccount': () => (_conta, flag) =>
        (horarioUnico && flag === 'horario_unico_caixa') ||
        (robos && flag === 'agent_bots'),
      'globalConfig/isOnChatwootCloud': () => false,
      'globalConfig/isMetaMessageSendingDisabled': () => false,
      'inboxes/getUIFlags': () => ({ isFetching: false }),
      'portals/allPortals': () => [],
      'inboxes/getInbox': () => () => webWidgetInbox,
      'inboxes/getInboxes': () => [webWidgetInbox],
      'inboxes/getInstagramInboxByInstagramId': () => () => null,
    },
    actions: {},
  });
  store.dispatch = vi.fn();
  return shallowMount(Settings, {
    global: {
      plugins: [store],
      renderStubDefaultSlot: true,
      mocks: {
        $t: key => key,
        $route: { params: { inboxId: '7', tab }, query: {}, name: 'x' },
        $router: { replace: vi.fn(), push: vi.fn() },
      },
    },
  });
};

const computeWhatsappUnauthorized = context =>
  Settings.computed.whatsappUnauthorized.call(context);

describe('Inbox Settings', () => {
  it('shows WhatsApp reauthorization for embedded signup inboxes without checking account feature flags', () => {
    const isFeatureEnabledonAccount = vi.fn(() => false);

    const result = computeWhatsappUnauthorized({
      accountId: 1,
      isAWhatsAppCloudChannel: true,
      isEmbeddedSignupWhatsApp: true,
      isFeatureEnabledonAccount,
      isOnChatwootCloud: true,
      inbox: {
        reauthorization_required: true,
      },
    });

    expect(result).toBe(true);
    expect(isFeatureEnabledonAccount).not.toHaveBeenCalled();
  });

  it('does not show WhatsApp reauthorization for manual WhatsApp inboxes', () => {
    const result = computeWhatsappUnauthorized({
      isAWhatsAppCloudChannel: true,
      isEmbeddedSignupWhatsApp: false,
      inbox: {
        reauthorization_required: true,
      },
    });

    expect(result).toBe(false);
  });

  // #3388/#3407: só some quando o servidor diz que a caixa não tem o recurso ou que a pessoa não pode mexer nele. Qualquer
  // outro erro mantém a aba, que diz que não abriu e tenta de novo.
  it.each([
    [
      'engine unavailable',
      { status: 503, data: { error: 'engine_unavailable' } },
      true,
    ],
    ['server error', { status: 500, data: {} }, true],
    ['no answer at all', undefined, true],
    ['not available', { status: 404, data: { error: 'not_available' } }, false],
    ['not allowed', { status: 401, data: {} }, false],
  ])('WhatsApp API tab on %s', async (_caso, response, tem) => {
    WhatsappHybridAPI.show.mockRejectedValueOnce({ response });
    const context = { isAWhatsAppCloudChannel: true, inbox: { id: 7 } };
    await Settings.methods.checkHybridAvailability.call(context);

    expect(context.hybridAvailable).toBe(tem);
  });

  // #1487: escolha única pelo ChoiceSelect (teclado WAI-ARIA, 44 px), nunca pelo Select antigo.
  it('uses ChoiceSelect for single choices, not the old Select', () => {
    expect(Settings.components.ChoiceSelect).toBeDefined();
    expect(Settings.components.SelectInput).toBeUndefined();
  });

  // #1487: nenhuma escolha da configuração da caixa renderiza <select> nativo.
  it('renders the inbox settings choices without any native select', async () => {
    const wrapper = mountSettings();
    await flushPromises();

    expect(
      wrapper.findAllComponents({ name: 'ChoiceSelect' }).length
    ).toBeGreaterThanOrEqual(4);
    expect(wrapper.find('select').exists()).toBe(false);
  });

  // #1619: com a flag horario_unico_caixa, a aba de horário mostra o horário do canal do fork.
  it.each([
    [false, 'WeeklyAvailability', 'HorarioDoCanal'],
    [true, 'HorarioDoCanal', 'WeeklyAvailability'],
  ])(
    'business hours tab with horario_unico_caixa=%s renders %s',
    async (horarioUnico, aparece, some) => {
      const wrapper = mountSettings({ horarioUnico, tab: 'business-hours' });
      await flushPromises();

      expect(wrapper.findComponent({ name: aparece }).exists()).toBe(true);
      expect(wrapper.findComponent({ name: some }).exists()).toBe(false);
    }
  );
  // #1648 — a aba "Agente de IA" por caixa só com a chave da conta; desligada, as abas da main.
  describe('AI agent tab per inbox', () => {
    const aba = (wrapper, chave) =>
      wrapper.vm.tabs.find(tab => tab.key === chave)?.name;
    const abrirAbaDoRobo = async wrapper => {
      wrapper.vm.selectedTabIndex = wrapper.vm.tabs.findIndex(
        tab => tab.key === 'bot-configuration'
      );
      await flushPromises();
    };

    it('off: the Bot tab with the original BotConfiguration and the Collaborators tab, as on main', async () => {
      const wrapper = mountSettings({ robos: true });
      await flushPromises();

      expect(aba(wrapper, 'bot-configuration')).toBe(
        'INBOX_MGMT.TABS.BOT_CONFIGURATION'
      );
      expect(aba(wrapper, 'collaborators')).toBe(
        'INBOX_MGMT.TABS.COLLABORATORS'
      );
      await abrirAbaDoRobo(wrapper);
      expect(wrapper.findComponent({ name: 'BotConfiguration' }).exists()).toBe(
        true
      );
      expect(wrapper.findComponent({ name: 'AbaAgenteDeIa' }).exists()).toBe(
        false
      );
    });

    it('on: the AI agent tab and the Users tab', async () => {
      const wrapper = mountSettings({ robos: true, porCaixa: true });
      await flushPromises();

      expect(aba(wrapper, 'bot-configuration')).toBe(
        'AGENTS.CAIXA_AGENTE_IA.ABA'
      );
      expect(aba(wrapper, 'collaborators')).toBe('AGENTS.CAIXA_USUARIOS.ABA');
      await abrirAbaDoRobo(wrapper);
      expect(wrapper.findComponent({ name: 'AbaAgenteDeIa' }).exists()).toBe(
        true
      );
    });
  });

  // #3325: a caixa do WhatsApp API não tem o campo do endereço na tela; salvar a tela não mexe nele.
  describe('webhook address on save', () => {
    const channelSaved = async ({ isWahaInbox, canManageIntegrations }) => {
      const dispatch = vi.fn();
      await Settings.methods.updateInbox.call({
        widgetBuilderStorageKey: 'key',
        currentInboxId: 7,
        inbox: {},
        portals: [],
        webhookUrl: 'https://example.com/hook',
        isWahaInbox,
        canManageIntegrations,
        $store: { dispatch },
        $t: key => key,
      });
      expect(dispatch).toHaveBeenCalledWith(
        'inboxes/updateInbox',
        expect.anything()
      );
      return dispatch.mock.calls[0][1].channel;
    };

    it('is not sent for a WhatsApp API inbox', async () => {
      const channel = await channelSaved({
        isWahaInbox: true,
        canManageIntegrations: true,
      });
      expect(channel).not.toHaveProperty('webhook_url');
    });

    it('is still sent for the other API inboxes, only by who manages integrations', async () => {
      const channel = await channelSaved({
        isWahaInbox: false,
        canManageIntegrations: true,
      });
      expect(channel.webhook_url).toBe('https://example.com/hook');

      const withoutKey = await channelSaved({
        isWahaInbox: false,
        canManageIntegrations: false,
      });
      expect(withoutKey).not.toHaveProperty('webhook_url');
    });
  });
});
