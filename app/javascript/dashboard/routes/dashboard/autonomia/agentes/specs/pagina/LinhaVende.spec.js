import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import LinhaVende from '../../components/pagina/LinhaVende.vue';
import VendasNoDirectAPI from 'dashboard/api/vendasNoDirect';

// #4010 — "O que Ana vende", no resumo da página do agente.
vi.mock('dashboard/api/vendasNoDirect', () => ({
  default: { getVendasDoAgente: vi.fn() },
}));
const push = vi.hoisted(() => vi.fn());
vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
withFullI18n('pt_BR');

const venda = (id, extra = {}) => ({
  care_id: id,
  kind: 'post',
  target_id: `p${id}`,
  perfil: 'instagram-9',
  text: `Curso ${id}`,
  can_change: true,
  ...extra,
});
const montar = async sales => {
  VendasNoDirectAPI.getVendasDoAgente.mockResolvedValue({ data: { sales } });
  const linha = mount(LinhaVende, { props: { agenteId: 5, nome: 'Ana' } });
  await flushPromises();
  return linha;
};

describe('LinhaVende', () => {
  beforeEach(() => vi.clearAllMocks());

  it('não vende em nenhum post, ou a leitura falhou: não aparece', async () => {
    expect((await montar([])).find('[data-linha]').exists()).toBe(false);

    VendasNoDirectAPI.getVendasDoAgente.mockRejectedValue(new Error('500'));
    const linha = mount(LinhaVende, { props: { agenteId: 5, nome: 'Ana' } });
    await flushPromises();
    expect(linha.find('[data-linha]').exists()).toBe(false);
  });

  it('um post: o texto, e Alterar abre o campo dele e volta para o agente', async () => {
    const linha = await montar([venda(1)]);
    expect(linha.find('h3').text()).toBe('O que Ana vende');
    expect(linha.find('p').text()).toBe('Curso 1');

    expect(linha.find('button').text()).toBe('Alterar');
    await linha.find('button').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'seus_posts_cuidar',
      params: { postId: 'p1' },
      query: { perfil: 'instagram-9', vende: 5 },
    });
  });

  it('um anúncio: Alterar abre o anúncio', async () => {
    const linha = await montar([venda(1, { kind: 'ad', target_id: 'a1' })]);
    await linha.find('button').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'campaigns_meta_ads_cuidar',
      params: { adId: 'a1' },
      query: { vende: 5 },
    });
  });

  it('vários: o primeiro, quantos mais, e Ver os posts', async () => {
    const linha = await montar([venda(1), venda(2), venda(3)]);
    expect(linha.find('p').text()).toContain('e mais 2');
    expect(linha.find('button').text()).toBe('Ver os posts');
    await linha.find('button').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'seus_posts_index',
      params: {},
      query: { perfil: 'instagram-9', dias: '90', vendem: '1' },
    });
  });

  it('quem não pode mudar vê o texto, sem botão', async () => {
    const linha = await montar([venda(1, { can_change: false })]);
    expect(linha.find('p').text()).toBe('Curso 1');
    expect(linha.find('button').exists()).toBe(false);
  });
});
