import { flushPromises, mount } from '@vue/test-utils';
import CartaoDoCanal from '../CartaoDoCanal.vue';

// #3614 — nome longo não empurra o "⋯" e a seta para fora do cartão: a coluna do cartão é minmax(0, 1fr) e o nome
// encurta com reticências, com o nome inteiro no title.
vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: chave => chave, locale: { value: 'pt_BR' } }),
}));
const push = vi.fn();
vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));
const generateAuthorization = vi.fn();
const alerta = vi.fn();
vi.mock('dashboard/composables', () => ({ useAlert: m => alerta(m) }));
vi.mock('dashboard/api/channel/microsoftClient', () => ({
  default: { generateAuthorization: (...a) => generateAuthorization(...a) },
}));

const NOME =
  'Atendimento Comercial da Corretora Central de Seguros e Benefícios do Brasil';

it('encurta o nome longo e guarda o nome inteiro no title', () => {
  const wrapper = mount(CartaoDoCanal, {
    props: {
      caixa: {
        id: 9,
        name: NOME,
        channel_type: 'Channel::Whatsapp',
        phone_number: '+5511900000001',
      },
      estado: 'funcionando',
      podeApagar: true,
      agora: 2_000_000,
    },
    global: {
      mocks: { $t: chave => chave },
      stubs: { RouterLink: { template: '<a><slot /></a>' } },
    },
  });

  expect(wrapper.get('li').classes()).toContain('grid-cols-1');
  const nome = wrapper.get('[data-nome]');
  expect(nome.classes()).toContain('truncate');
  expect(nome.attributes('title')).toBe(NOME);
  expect(wrapper.find('[data-mais-opcoes]').exists()).toBe(true);
  // A seta ">" fica na linha do selo, no rodapé do cartão.
  const rodape = wrapper.get('[data-selo]').element.parentElement;
  expect(rodape.querySelector('.i-lucide-chevron-right')).not.toBeNull();
});

// #3794 — a caixa de e-mail que pede login diz o nome e o botão do topo da tela do canal e do Guia ("A Microsoft
// pediu…", "Entrar com a Microsoft"), e o botão já abre o login. Quem só vê lê o nome de quem resolve.
describe('caixa de e-mail que pede login', () => {
  const montar = (podeEntrar, quemResolve = '') =>
    mount(CartaoDoCanal, {
      props: {
        caixa: {
          id: 7,
          name: 'Atendimento',
          channel_type: 'Channel::Email',
          provider: 'microsoft',
          email: 'contato@empresa-exemplo.com.br',
          reauthorization_required: true,
        },
        estado: 'pede_login',
        podeEntrar,
        quemResolve,
        agora: 2_000_000,
      },
      global: {
        mocks: { $t: chave => chave },
        stubs: { RouterLink: { template: '<a><slot /></a>' } },
      },
    });

  beforeEach(() => {
    push.mockReset();
    generateAuthorization.mockReset();
  });

  it('usa o nome e o botão do topo da tela do canal', () => {
    const wrapper = montar(true);

    expect(wrapper.get('[data-frase]').text()).toContain(
      'CANAIS_DE_ATENDIMENTO.CARTAO.PEDE_LOGIN_EMAIL'
    );
    expect(wrapper.get('[data-resolver]').text()).toBe(
      'CANAIS_DE_ATENDIMENTO.CANAL.AVISO.EMAIL.ENTRAR.BOTAO'
    );
  });

  it('abre o login da Microsoft no próprio toque', async () => {
    generateAuthorization.mockResolvedValue({ data: { url: '#login' } });
    const wrapper = montar(true);

    await wrapper.get('[data-resolver]').trigger('click');
    await flushPromises();

    expect(generateAuthorization).toHaveBeenCalledWith({
      email: 'contato@empresa-exemplo.com.br',
      inbox_id: 7,
    });
    expect(push).not.toHaveBeenCalled();
  });

  it('leva à tela do canal quando o login não abre', async () => {
    generateAuthorization.mockRejectedValue(new Error('falhou'));
    const wrapper = montar(true);

    await wrapper.get('[data-resolver]').trigger('click');
    await flushPromises();

    expect(push).toHaveBeenCalledWith({
      name: 'settings_inbox_show',
      params: { inboxId: 7 },
    });
    expect(alerta).toHaveBeenCalledWith(
      'CANAIS_DE_ATENDIMENTO.CARTAO.LOGIN_NAO_ABRIU'
    );
  });

  it('diz a quem só vê o nome de quem resolve', () => {
    expect(montar(false, 'Ana Souza').get('[data-sem-permissao]').text()).toBe(
      'CANAIS_DE_ATENDIMENTO.CANAL.QUEM_RESOLVE'
    );
  });

  it('sem nome, diz a quem só vê para abrir o canal', () => {
    expect(montar(false).get('[data-sem-permissao]').text()).toBe(
      'CANAIS_DE_ATENDIMENTO.CARTAO.SEM_PERMISSAO_NA_LISTA'
    );
  });
});
