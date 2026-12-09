import { mount, flushPromises } from '@vue/test-utils';
import { ref, reactive, nextTick } from 'vue';
import IntegrationHooks from '../IntegrationHooks.vue';

// #3530: quem veio pôr a chave (?voltar=) volta sozinho só quando a chave da conta entra; e a leitura que falha não
// deixa a tela vazia.
const integration = ref({});

vi.mock('dashboard/composables/useIntegrationHook', () => ({
  useIntegrationHook: () => ({
    integration,
    isIntegrationMultiple: ref(false),
    isIntegrationSingle: ref(true),
    isHookTypeInbox: ref(false),
  }),
}));

const VOLTAR = '/app/accounts/1/agentes/7';

const montar = ({ dispatch }) => {
  const getters = reactive({
    'integrations/getUIFlags': { isFetching: false },
  });
  const store = {
    getters,
    dispatch: vi.fn(async () => {
      getters['integrations/getUIFlags'] = { isFetching: true };
      await dispatch();
      getters['integrations/getUIFlags'] = { isFetching: false };
    }),
  };
  const push = vi.fn();
  const wrapper = mount(IntegrationHooks, {
    props: { integrationId: 'crm_kanban_ai' },
    global: {
      mocks: {
        $t: key => key,
        $store: store,
        $route: { query: { voltar: VOLTAR } },
        $router: { push },
      },
      stubs: {
        SettingsLayout: { template: '<div><slot name="body" /></div>' },
        BaseSettingsHeader: true,
        ChaveDaIaDaConta: true,
        SingleIntegrationHooks: true,
        MultipleIntegrationHooks: true,
        NewHook: true,
        'woot-modal': true,
        'woot-delete-modal': true,
        NextButton: {
          props: ['label'],
          emits: ['click'],
          template: '<button @click="$emit(\'click\')">{{ label }}</button>',
        },
      },
    },
  });
  return { wrapper, push };
};

describe('IntegrationHooks (#3530)', () => {
  it('não volta só porque a lista recarregou, e volta quando a chave da conta entra', async () => {
    integration.value = { id: 'crm_kanban_ai', enabled: false, hooks: [] };
    const { push } = montar({ dispatch: async () => {} });
    await flushPromises();
    expect(push).not.toHaveBeenCalled();

    integration.value = {
      id: 'crm_kanban_ai',
      enabled: true,
      hooks: [{ id: 1, status: true, settings: {} }],
    };
    await nextTick();
    expect(push).toHaveBeenCalledWith(VOLTAR);
  });

  it('com a chave da instalação ligada, volta quando a chave da conta entra', async () => {
    integration.value = { id: 'crm_kanban_ai', enabled: true, hooks: [] };
    const { push } = montar({ dispatch: async () => {} });
    await flushPromises();
    integration.value = {
      id: 'crm_kanban_ai',
      enabled: true,
      hooks: [{ id: 1, status: true, settings: {} }],
    };
    await nextTick();
    expect(push).toHaveBeenCalledWith(VOLTAR);
  });

  it('a leitura que falhou diz o que houve e deixa tentar de novo ou voltar', async () => {
    integration.value = {};
    const dispatch = vi.fn(async () => {});
    const { wrapper, push } = montar({ dispatch });
    await flushPromises();

    const aviso = wrapper.find('[data-integracao-nao-carregou]');
    expect(aviso.exists()).toBe(true);
    expect(aviso.text()).toContain('INTEGRATION_APPS.NAO_CARREGOU.TEXTO');
    await aviso.findAll('button')[0].trigger('click');
    await flushPromises();
    expect(dispatch).toHaveBeenCalledTimes(2);
    // Falhou de novo: o aviso continua, com a volta para a tela de onde a pessoa veio.
    await wrapper
      .findAll('[data-integracao-nao-carregou] button')[1]
      .trigger('click');
    expect(push).toHaveBeenCalledWith(VOLTAR);
  });
});
