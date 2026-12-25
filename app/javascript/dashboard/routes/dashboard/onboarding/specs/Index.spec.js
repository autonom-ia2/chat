import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import Index from '../Index.vue';

const { finishOnboarding, dispatch, push, conta } = vi.hoisted(() => ({
  finishOnboarding: vi.fn(),
  dispatch: vi.fn(),
  push: vi.fn(),
  conta: { name: 'Pneus Sul', custom_attributes: {} },
}));

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));
vi.mock('dashboard/composables', () => ({
  useAlert: vi.fn(),
  useTrack: vi.fn(),
}));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
  useMapGetter: () => ref({ name: 'Carla', email: 'carla@example.com' }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    currentAccount: ref(conta),
    finishOnboarding,
  }),
}));
vi.mock('dashboard/composables/useConfig', () => ({
  useConfig: () => ({
    enabledLanguages: [{ iso_639_1_code: 'pt_BR', name: 'Português' }],
  }),
}));

const continuar = async () => {
  const wrapper = mount(Index, {
    global: {
      stubs: {
        OnboardingLayout: { template: '<div><slot /></div>' },
        OnboardingFormSelect: true,
        Avatar: true,
        Icon: true,
      },
    },
  });
  await flushPromises();
  await wrapper.find('form').trigger('submit');
  await flushPromises();
};

describe('dados da empresa na conta nova', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    conta.custom_attributes = {};
  });

  it('sem site, segue para o painel', async () => {
    await continuar();

    expect(finishOnboarding).toHaveBeenCalledWith(
      expect.objectContaining({ name: 'Pneus Sul', website: '' })
    );
    expect(push).toHaveBeenCalledWith({
      name: 'home',
      params: { accountId: 1 },
    });
  });

  it('com site, manda o endereço completo', async () => {
    conta.custom_attributes = { website: 'pneussul.example.com' };
    await continuar();

    expect(finishOnboarding).toHaveBeenCalledWith(
      expect.objectContaining({ website: 'https://pneussul.example.com' })
    );
  });
});
