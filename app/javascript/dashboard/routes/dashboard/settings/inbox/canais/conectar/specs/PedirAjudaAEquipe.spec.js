import { mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import PedirAjudaAEquipe from '../PedirAjudaAEquipe.vue';
import { abrirEmail } from '../../adicionar/abrirEmail';

const push = vi.fn();
vi.mock('vue-router', () => ({
  useRouter: () => ({ push }),
  useRoute: () => ({ params: { accountId: '3' } }),
}));
vi.mock('../../adicionar/abrirEmail', () => ({ abrirEmail: vi.fn() }));

const montar = (props, email = 'suporte@exemplo.com') =>
  mount(PedirAjudaAEquipe, {
    props: { motivo: 'LISTA_NAO_CARREGA', discreto: true, ...props },
    global: {
      plugins: [
        createStore({
          getters: {
            'globalConfig/get': () => ({ whatsappConnectionHelpEmail: email }),
            getCurrentUser: () => ({ available_name: 'Ana' }),
            'accounts/getAccount': () => () => ({ name: 'Loja' }),
          },
        }),
      ],
      mocks: { $t: chave => chave },
    },
  });

// #3731: o mesmo pedido de ajuda serve sobre o fundo escuro (o topo da lista de canais).
describe('PedirAjudaAEquipe', () => {
  beforeEach(() => vi.clearAllMocks());

  it('no escuro: o link e o aviso do endereço ficam em branco', async () => {
    const wrapper = montar({
      noEscuro: true,
      prefixo: 'CANAIS_DE_ATENDIMENTO.AJUDA_DO_CANAL',
      linhas: [],
    });
    const link = wrapper.get('[data-pedir-ajuda]');
    expect(link.classes()).toContain('text-white');
    await link.trigger('click');
    expect(abrirEmail).toHaveBeenCalledTimes(1);
    expect(
      wrapper.findComponent({ name: 'AvisoDoEndereco' }).props('noEscuro')
    ).toBe(true);
  });

  it('no claro: o link de sempre, azul', () => {
    const link = montar({}).get('[data-pedir-ajuda]');
    expect(link.classes()).toContain('text-n-blue-11');
    expect(link.classes()).not.toContain('text-white');
  });

  it('sem endereço na instalação: leva à Central de Ajuda', async () => {
    const wrapper = montar({ linhas: [] }, '');
    await wrapper.get('[data-pedir-ajuda]').trigger('click');
    expect(abrirEmail).not.toHaveBeenCalled();
    expect(push).toHaveBeenCalledWith({
      name: 'central_de_ajuda',
      params: { accountId: '3' },
    });
  });
});
