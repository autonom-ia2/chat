import { mount } from '@vue/test-utils';
import { nextTick, ref } from 'vue';
import { contaQueFazSozinha } from '../com-guia/jeitoDeFazer';
import PrimeirosPassosPorta from '../PrimeirosPassosPorta.vue';

const ligada = ref(true);
const isAdmin = ref(true);
const router = { push: vi.fn(), replace: vi.fn() };
vi.mock('vue-router', async original => ({
  ...(await original()),
  useRouter: () => router,
}));
vi.mock('vue-i18n', async original => ({
  ...(await original()),
  useI18n: () => ({ t: chave => chave }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(24),
    accountScopedRoute: name => ({ name }),
    isCloudFeatureEnabled: () => ligada.value,
  }),
}));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin }),
}));

describe('PrimeirosPassosPorta', () => {
  const abrir = props =>
    mount(PrimeirosPassosPorta, {
      props,
      global: { stubs: { ComOGuia: true, FirstSteps: true } },
    });

  beforeEach(() => {
    vi.clearAllMocks();
    ligada.value = true;
    isAdmin.value = true;
    contaQueFazSozinha.value = null;
  });

  it('desligada, mostra a lista de sempre e não leva a lugar nenhum', () => {
    ligada.value = false;
    const wrapper = abrir({ naConversa: true });

    expect(wrapper.find('first-steps-stub').exists()).toBe(true);
    expect(wrapper.find('button').exists()).toBe(false);
    expect(router.replace).not.toHaveBeenCalled();
  });

  it('ligada, quem não é administrador fica com a lista dele, sem convite para montar a conta', () => {
    isAdmin.value = false;
    const wrapper = abrir({ naConversa: true });

    expect(wrapper.find('first-steps-stub').exists()).toBe(true);
    expect(wrapper.find('com-o-guia-stub').exists()).toBe(false);
    expect(wrapper.find('button').exists()).toBe(false);
    expect(router.replace).not.toHaveBeenCalled();
  });

  it('ligada, abre com o Guia; em Conversas, leva para a tela inteira', () => {
    expect(abrir().find('com-o-guia-stub').exists()).toBe(true);
    expect(router.replace).not.toHaveBeenCalled();

    abrir({ naConversa: true });
    expect(router.replace).toHaveBeenCalledWith({ name: 'first_steps' });
  });

  it('"Fazer sozinho" abre a lista, e dela dá para voltar ao Guia', async () => {
    const wrapper = abrir();
    wrapper.findComponent({ name: 'ComOGuia' }).vm.$emit('sozinha');
    await nextTick();
    expect(wrapper.find('first-steps-stub').exists()).toBe(true);

    await wrapper.find('button').trigger('click');
    expect(wrapper.find('com-o-guia-stub').exists()).toBe(true);
  });
});
