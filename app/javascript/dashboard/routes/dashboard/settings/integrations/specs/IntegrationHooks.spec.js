import { mount, flushPromises } from '@vue/test-utils';
import { ref, reactive } from 'vue';
import IntegrationHooks from '../IntegrationHooks.vue';

// #3530: a leitura que falha não deixa a tela vazia, e o "Voltar" do aviso leva para a tela de onde a pessoa veio
// (?voltar=). A volta depois de salvar a chave fica com ChaveDaIaDaConta.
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

const montar = ({ dispatch, integracoes = [], query = { voltar: VOLTAR } }) => {
  const getters = reactive({
    'integrations/getUIFlags': { isFetching: false },
    'integrations/getAppIntegrations': integracoes,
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
        $route: { query, params: { accountId: '1' } },
        $router: { push },
      },
      stubs: {
        SettingsLayout: {
          template: '<div><slot name="header" /><slot name="body" /></div>',
        },
        BaseSettingsHeader: {
          name: 'BaseSettingsHeader',
          props: ['backButtonLabel'],
          template: '<header />',
        },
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

  it('a integração que não existe na conta diz isso e só oferece voltar', async () => {
    integration.value = {};
    const { wrapper, push } = montar({
      dispatch: vi.fn(async () => {}),
      integracoes: [{ id: 'slack' }],
    });
    await flushPromises();

    const aviso = wrapper.find('[data-integracao-nao-carregou]');
    expect(aviso.text()).toContain('INTEGRATION_APPS.NAO_CARREGOU.NAO_EXISTE');
    const botoes = aviso.findAll('button');
    expect(botoes).toHaveLength(1);
    await botoes[0].trigger('click');
    expect(push).toHaveBeenCalledWith(VOLTAR);
  });

  it('quem veio de outra tela vê só "Salvar e voltar": o cartão com "Conectar" fica de fora', async () => {
    integration.value = { id: 'crm_kanban_ai', hooks: [] };
    const integracoes = [{ id: 'crm_kanban_ai' }];
    const veio = montar({ dispatch: vi.fn(async () => {}), integracoes });
    await flushPromises();
    expect(
      veio.wrapper.findComponent({ name: 'SingleIntegrationHooks' }).exists()
    ).toBe(false);

    const direto = montar({
      dispatch: vi.fn(async () => {}),
      integracoes,
      query: {},
    });
    await flushPromises();
    expect(
      direto.wrapper.findComponent({ name: 'SingleIntegrationHooks' }).exists()
    ).toBe(true);
  });

  it('quem veio de outra tela não vê "‹ Integrações": a faixa da chave leva de volta; com um "voltar" que não vale, ele aparece', async () => {
    integration.value = { id: 'crm_kanban_ai', hooks: [] };
    const integracoes = [{ id: 'crm_kanban_ai' }];
    const voltarDe = ({ wrapper }) =>
      wrapper
        .findComponent({ name: 'BaseSettingsHeader' })
        .props('backButtonLabel');

    const veio = montar({ dispatch: vi.fn(async () => {}), integracoes });
    await flushPromises();
    expect(voltarDe(veio)).toBe('');

    const invalido = montar({
      dispatch: vi.fn(async () => {}),
      integracoes,
      query: { voltar: 'https://outro-site.example' },
    });
    await flushPromises();
    expect(voltarDe(invalido)).toBe('INTEGRATION_SETTINGS.HEADER');
  });
});
