import { flushPromises, mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import CuidarDono from '../CuidarDono.vue';
import CuidarLigado from '../CuidarLigado.vue';
import { painelDoCuidado } from './painelDoCuidado';
import MaterialDoPost from 'dashboard/routes/dashboard/autonomia/agentes/components/doPost/MaterialDoPost.vue';
import MaterialLinha from 'dashboard/routes/dashboard/autonomia/agentes/components/pagina/MaterialLinha.vue';

// #2487 (PR 3b do #2436): o material só deste post ou anúncio na tela do cuidado. O anexo só aparece ao mudar um cuidado que
// já existe: junto da mensagem do privado ou, sem ela, na última tela. Depois de ligar não se pede mais nada (#3306).
const api = vi.hoisted(() => ({
  materiais: vi.fn(),
  anexar: vi.fn(),
  tirar: vi.fn(),
}));
vi.mock('dashboard/api/agentesDoPost', () => ({ default: api }));
const rota = { path: '/cuidar', params: {}, query: {} };
vi.mock('vue-router', () => ({
  useRouter: () => ({
    push: vi.fn(),
    replace: vi.fn(),
    resolve: ({ path, query }) => ({
      fullPath: `${path}?${new URLSearchParams(query)}`,
    }),
  }),
  useRoute: () => rota,
}));
vi.mock('dashboard/components-next/contato-relacao/useProximaLigada', () => ({
  useProximaLigada: () => ({ value: false }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('dashboard/composables/useCanManage', () => ({
  usePermissionGranted: () => ({ value: true }),
}));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin: { value: true } }),
}));
vi.mock(
  'dashboard/routes/dashboard/autonomia/agentes/composables/usePermissoesDaJornada',
  () => ({
    usePermissoesDaJornada: () => ({ podeConectarCanal: { value: true } }),
  })
);

const painel = (extra = {}) =>
  painelDoCuidado({
    modes: ['private'],
    message: 'Oi! O seguro sai a partir de R$ 39.',
    para_quem: 'Quem perguntar o preço',
    ...extra,
  });

const i18n = () =>
  createI18n({ legacy: false, locale: 'pt_BR', missingWarn: false });
const montadas = [];
const montar = async (componente, props) => {
  const wrapper = mount(componente, { props, global: { plugins: [i18n()] } });
  montadas.push(wrapper);
  await flushPromises();
  return wrapper;
};
const dono = async data => {
  const wrapper = await montar(CuidarDono, {
    data,
    preview: vi.fn().mockResolvedValue(null),
  });
  await wrapper.find('[data-ia-dono-next]').trigger('click');
  await flushPromises();
  return wrapper;
};
describe('#2487 · o material só do post na tela do cuidado', () => {
  beforeEach(() => {
    Object.values(api).forEach(fn => fn.mockReset());
    api.materiais.mockResolvedValue({ data: { materiais: [] } });
  });
  afterEach(() => {
    montadas.splice(0).forEach(wrapper => wrapper.unmount());
  });

  it('cuidado novo: sem anexar', async () => {
    const wrapper = await dono(painel());

    expect(wrapper.find('[data-anexar]').exists()).toBe(false);
    expect(api.materiais).not.toHaveBeenCalled();
  });

  it('cuidado que já existe: anexar junto da mensagem', async () => {
    const wrapper = await dono(painel({ care: 'on', care_id: 9 }));

    expect(wrapper.find('[data-anexar]').exists()).toBe(true);
    expect(wrapper.find('[data-ia-dono-material]').text()).toContain(
      'MATERIAL.TEXTO'
    );
    expect(api.materiais).toHaveBeenCalledWith(9);
  });

  it('só no comentário: anexar na última tela', async () => {
    const wrapper = await dono(
      painel({ care: 'on', care_id: 9, modes: ['comment'] })
    );

    expect(wrapper.find('[data-ia-dono-start]').exists()).toBe(true);
    expect(wrapper.find('[data-anexar]').exists()).toBe(true);
  });

  it('sem a IA escrevendo (sem `writes`), sem o anexo', async () => {
    const wrapper = await dono(painel({ writes: undefined, care_id: 9 }));

    expect(wrapper.find('[data-ia-dono-material]').exists()).toBe(false);
  });

  it('logo depois de ligar, nada mais é pedido', async () => {
    const wrapper = await montar(CuidarLigado, {
      data: painel({ care: 'on', care_id: 9 }),
      canManage: true,
      started: 'new',
    });

    expect(wrapper.find('[data-anexar]').exists()).toBe(false);
  });
});

describe('#2487 · a lista do material só do post', () => {
  const LENDO = {
    id: 31,
    reference: 'Tabela.txt',
    source_type: 'txt',
    status: 'processing',
    agente: 'Ana',
    review: {},
  };
  const PRONTO = {
    ...LENDO,
    status: 'ready',
    review: { status: 'accepted', reviewed_at: '2026-11-02T10:00:00Z' },
  };
  const lista = materiais => ({ data: { materiais } });
  const material = props =>
    montar(MaterialDoPost, { careId: 9, podeMudar: true, ...props });

  beforeEach(() => {
    Object.values(api).forEach(fn => fn.mockReset());
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });
  });
  afterEach(() => {
    montadas.splice(0).forEach(wrapper => wrapper.unmount());
    vi.useRealTimers();
  });

  const passar = async () => {
    vi.advanceTimersByTime(5000);
    await flushPromises();
  };

  it('relê enquanto lê e para quando fica pronto', async () => {
    api.materiais
      .mockResolvedValueOnce(lista([LENDO]))
      .mockResolvedValue(lista([PRONTO]));
    await material();

    await passar();
    await passar();

    expect(api.materiais).toHaveBeenCalledTimes(2);
  });

  it('uma falha no meio da leitura não congela a linha, e o aviso sai quando dá certo', async () => {
    api.materiais
      .mockResolvedValueOnce(lista([LENDO]))
      .mockRejectedValueOnce(new Error('rede'))
      .mockResolvedValue(lista([PRONTO]));
    const wrapper = await material();

    await passar();
    expect(wrapper.find('[data-material-erro]').text()).toContain('ERRO_LISTA');
    await passar();

    expect(api.materiais).toHaveBeenCalledTimes(3);
    expect(wrapper.find('[data-material-erro]').exists()).toBe(false);
  });

  it('ao sair da tela, para de reler', async () => {
    api.materiais.mockResolvedValue(lista([LENDO]));
    const wrapper = await material();

    wrapper.unmount();
    montadas.splice(montadas.indexOf(wrapper), 1);
    await passar();

    expect(api.materiais).toHaveBeenCalledTimes(1);
  });

  it('tirar que falha avisa e mantém a linha', async () => {
    api.materiais.mockResolvedValue(lista([PRONTO]));
    api.tirar.mockRejectedValue(new Error('rede'));
    const wrapper = await material();

    wrapper.findComponent(MaterialLinha).vm.$emit('tirar', PRONTO);
    await flushPromises();

    expect(api.tirar).toHaveBeenCalledWith(9, 31);
    expect(wrapper.find('[data-material-erro]').text()).toContain('ERRO_TIRAR');
    expect(wrapper.findAllComponents(MaterialLinha)).toHaveLength(1);
  });
});
