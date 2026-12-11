import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import MaisAjustes from '../MaisAjustes.vue';

// #3669 — a parte "Mais ajustes": escolha salva na hora com Desfazer, erro com Tentar de novo e ajuda na segunda falha,
// modo leitura, técnico recolhido e apagar.
vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (chave, valores) =>
      valores ? `${chave}|${JSON.stringify(valores)}` : chave,
  }),
}));
const push = vi.fn();
vi.mock('vue-router', () => ({
  useRouter: () => ({
    push,
    currentRoute: { value: { params: { accountId: '1', inboxId: '9' } } },
  }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

const CAIXA = {
  id: 9,
  name: 'Atendimento',
  channel_type: 'Channel::Api',
  waha_provider: 'waha',
  lock_to_single_conversation: false,
};

const PORTAIS = [{ id: 3, slug: 'ajuda', name: 'Ajuda' }];
const montar = ({
  caixa = CAIXA,
  props = {},
  updateInbox,
  slots,
  portais = PORTAIS,
} = {}) => {
  const atualizar = updateInbox || vi.fn();
  const apagarFoto = vi.fn();
  const store = createStore({
    getters: {
      'portals/allPortals': () => portais,
      getCurrentUser: () => ({ name: 'Ana Souza' }),
    },
    actions: {
      'inboxes/updateInbox': (_contexto, dados) => atualizar(dados),
      'inboxes/deleteInboxAvatar': (_contexto, id) => apagarFoto(id),
      'inboxes/resetSecret': vi.fn(),
    },
  });
  const wrapper = mount(MaisAjustes, {
    props: { inbox: caixa, podeMudar: true, ...props },
    slots,
    global: {
      plugins: [store],
      mocks: { $t: chave => chave },
      stubs: {
        ApagarCanalDialog: {
          template: '<div data-janela-de-apagar />',
          methods: { abrir: vi.fn() },
        },
        PedirAjudaAEquipe: {
          props: ['motivo', 'prefixo'],
          template:
            '<button data-pedir-ajuda>{{ prefixo }}.{{ motivo }}</button>',
        },
        LogoDoCanal: true,
        AccessToken: true,
        ChoiceSelect: true,
        RouterLink: {
          props: ['to'],
          template: '<a :data-para="to.params.tab || to.name"><slot /></a>',
        },
      },
    },
  });
  return { wrapper, atualizar, apagarFoto };
};

const escolher = (wrapper, cartao, opcao) =>
  wrapper
    .get(`[data-cartao="${cartao}"] [data-opcao="${opcao}"] input`)
    .trigger('change');

describe('MaisAjustes', () => {
  beforeEach(() => push.mockReset());

  it('salva a escolha na hora, só com o campo dela, e desfaz', async () => {
    const { wrapper, atualizar } = montar();

    await escolher(wrapper, 'escreve-de-novo', 'true');
    await flushPromises();

    expect(atualizar).toHaveBeenLastCalledWith({
      id: 9,
      formData: false,
      lock_to_single_conversation: true,
    });
    expect(wrapper.find('[data-salvo]').exists()).toBe(true);

    await wrapper.get('[data-desfazer]').trigger('click');
    await flushPromises();

    expect(atualizar).toHaveBeenLastCalledWith({
      id: 9,
      formData: false,
      lock_to_single_conversation: false,
    });
    expect(wrapper.find('[data-desfeito]').exists()).toBe(true);
  });

  it('não deu para salvar: mantém a escolha, oferece Tentar de novo e, na segunda falha, a ajuda', async () => {
    const updateInbox = vi.fn().mockRejectedValue(new Error('rede'));
    const { wrapper } = montar({ updateInbox });

    await escolher(wrapper, 'escreve-de-novo', 'true');
    await flushPromises();

    const cartao = wrapper.get('[data-cartao="escreve-de-novo"]');
    expect(cartao.get('[data-opcao="true"] input').element.checked).toBe(true);
    expect(cartao.text()).toContain('SALVO.ERRO_TITULO');
    expect(cartao.find('[data-pedir-ajuda]').exists()).toBe(false);

    const tentar = cartao
      .findAll('button')
      .find(botao => botao.text().includes('SALVO.TENTAR'));
    await tentar.trigger('click');
    await flushPromises();

    expect(updateInbox).toHaveBeenCalledTimes(2);
    expect(cartao.get('[data-pedir-ajuda]').text()).toBe(
      'CANAIS_DE_ATENDIMENTO.CANAL.SUPORTE.AJUSTE'
    );
  });

  it('escolha feita enquanto a anterior salva vai depois, e só a última', async () => {
    let soltar;
    const updateInbox = vi
      .fn()
      .mockImplementationOnce(
        () =>
          new Promise(resolve => {
            soltar = resolve;
          })
      )
      .mockResolvedValue();
    const { wrapper } = montar({ updateInbox });

    await escolher(wrapper, 'escreve-de-novo', 'true');
    await escolher(wrapper, 'escreve-de-novo', 'false');
    await escolher(wrapper, 'escreve-de-novo', 'true');
    await escolher(wrapper, 'escreve-de-novo', 'false');
    expect(updateInbox).toHaveBeenCalledTimes(1);
    expect(
      wrapper.get('[data-cartao="escreve-de-novo"] [data-opcao="false"] input')
        .element.checked
    ).toBe(true);

    soltar();
    await flushPromises();

    expect(updateInbox).toHaveBeenCalledTimes(2);
    expect(updateInbox).toHaveBeenLastCalledWith({
      id: 9,
      formData: false,
      lock_to_single_conversation: false,
    });
  });

  it('nome e foto: não salva nome vazio e manda só nome (e foto)', async () => {
    const { wrapper, atualizar } = montar();
    const campo = wrapper.get('[data-nome-do-canal]');

    await campo.setValue('  ');
    await wrapper.get('[data-salvar-nome]').trigger('click');
    expect(wrapper.find('[data-nome-vazio]').exists()).toBe(true);
    expect(atualizar).not.toHaveBeenCalled();

    await campo.setValue('Vendas');
    await wrapper.get('[data-salvar-nome]').trigger('click');
    await flushPromises();
    expect(atualizar).toHaveBeenCalledWith({ id: 9, name: 'Vendas' });
  });

  it('foto salva e depois tirada some da tela', async () => {
    URL.createObjectURL = vi.fn(() => 'blob:foto');
    URL.revokeObjectURL = vi.fn();
    const { wrapper, atualizar } = montar();
    const entrada = wrapper.get('[data-entrada-da-foto]');
    const arquivo = new File(['x'], 'foto.png', { type: 'image/png' });
    Object.defineProperty(entrada.element, 'files', { value: [arquivo] });
    await entrada.trigger('change');
    expect(wrapper.get('[data-foto] img').attributes('src')).toBe('blob:foto');

    await wrapper.get('[data-salvar-nome]').trigger('click');
    await flushPromises();
    expect(atualizar).toHaveBeenCalledWith({
      id: 9,
      name: 'Atendimento',
      avatar: arquivo,
    });
    expect(URL.revokeObjectURL).toHaveBeenCalledWith('blob:foto');
  });

  it('remover a foto só marca: sai no Salvar, e Desfazer volta atrás', async () => {
    const { wrapper, atualizar, apagarFoto } = montar({
      caixa: { ...CAIXA, avatar_url: 'https://exemplo.test/foto.png' },
    });
    await wrapper.get('[data-tirar-foto]').trigger('click');
    expect(apagarFoto).not.toHaveBeenCalled();
    expect(wrapper.find('[data-foto] img').exists()).toBe(false);
    expect(wrapper.find('[data-foto-vai-sair]').exists()).toBe(true);

    await wrapper.get('[data-desfazer-remover]').trigger('click');
    expect(wrapper.get('[data-foto] img').attributes('src')).toBe(
      'https://exemplo.test/foto.png'
    );
    expect(wrapper.get('[data-salvar-nome]').attributes()).toHaveProperty(
      'disabled'
    );

    await wrapper.get('[data-tirar-foto]').trigger('click');
    await wrapper.get('[data-salvar-nome]').trigger('click');
    await flushPromises();
    expect(atualizar).toHaveBeenCalledWith({ id: 9, name: 'Atendimento' });
    expect(apagarFoto).toHaveBeenCalledWith(9);
    expect(wrapper.find('[data-foto] img').exists()).toBe(false);
    expect(wrapper.find('[data-foto-vai-sair]').exists()).toBe(false);
  });

  it('chat do site sem central de ajuda: leva a criar uma, sem lista vazia', () => {
    const { wrapper } = montar({
      caixa: { id: 9, name: 'Site', channel_type: 'Channel::WebWidget' },
      portais: [],
    });
    const central = wrapper.get('[data-cartao="central-de-ajuda"]');

    expect(central.find('[data-sem-central]').exists()).toBe(true);
    expect(central.get('[data-criar-central]').attributes('data-para')).toBe(
      'portals_new'
    );
    expect(central.find('choice-select-stub').exists()).toBe(false);
  });

  it('na frente só nome e foto; o resto em Mais opções, recolhido, dizendo o que vale hoje', async () => {
    const { wrapper } = montar({
      caixa: {
        id: 9,
        name: 'Site',
        channel_type: 'Channel::WebWidget',
        sender_name_type: 'professional',
      },
    });
    const botao = wrapper.get('[data-abrir-opcoes]');

    expect(botao.attributes('aria-expanded')).toBe('false');
    expect(wrapper.get('#ajustes-opcoes').isVisible()).toBe(false);
    const resumo = wrapper.findAll('[data-resumo-opcao]').map(r => r.text());
    expect(resumo).toEqual([
      'CANAIS_DE_ATENDIMENTO.CANAL.MAIS_AJUSTES.OPCOES.RESUMO_NOME|{"nome":"Site"}',
      'CANAIS_DE_ATENDIMENTO.CANAL.MAIS_AJUSTES.OPCOES.RESUMO_CENTRAL|{"central":"CANAIS_DE_ATENDIMENTO.CANAL.MAIS_AJUSTES.CENTRAL_DE_AJUDA.NENHUMA"}',
    ]);
    await botao.trigger('click');
    expect(botao.attributes('aria-expanded')).toBe('true');
  });

  it('quem só pode ver lê tudo, sem salvar nem apagar', () => {
    const { wrapper } = montar({ props: { podeMudar: false } });

    expect(wrapper.get('[data-nome-do-canal]').attributes()).toHaveProperty(
      'disabled'
    );
    expect(wrapper.find('[data-salvar-nome]').exists()).toBe(false);
    expect(wrapper.find('[data-trocar-foto]').exists()).toBe(false);
    expect(wrapper.find('[data-salvo-com-desfazer]').exists()).toBe(false);
    expect(wrapper.find('[data-cartao="apagar"]').exists()).toBe(false);
    wrapper
      .findAll('[data-cartao="escreve-de-novo"] input')
      .forEach(entrada =>
        expect(entrada.attributes()).toHaveProperty('disabled')
      );
  });

  it('WhatsApp do celular: apagar oferece trocar de celular antes', () => {
    const { wrapper } = montar();
    const apagar = wrapper.get('[data-cartao="apagar"]');

    expect(apagar.text()).toContain('APAGAR.FRASE');
    expect(apagar.get('[data-trocar-de-celular]').attributes('data-para')).toBe(
      'connection'
    );
  });

  it('o técnico vem recolhido e abre no toque; chega aberto quando pedido', async () => {
    const tecnico = { tecnico: '<p data-configuracao>config</p>' };
    const { wrapper } = montar({ props: { temTecnico: true }, slots: tecnico });
    const botao = wrapper.get('[data-abrir-tecnico]');

    expect(botao.attributes('aria-expanded')).toBe('false');
    expect(wrapper.get('[data-tecnico]').isVisible()).toBe(false);
    await botao.trigger('click');
    expect(botao.attributes('aria-expanded')).toBe('true');

    const aberto = montar({
      props: { temTecnico: true, abrirTecnico: true },
      slots: tecnico,
    }).wrapper;
    expect(aberto.get('[data-abrir-tecnico]').attributes('aria-expanded')).toBe(
      'true'
    );
    expect(aberto.find('[data-configuracao]').exists()).toBe(true);
  });

  it('chat do site: nome nas respostas e central de ajuda; sem técnico vazio', () => {
    const { wrapper } = montar({
      caixa: { id: 9, name: 'Site', channel_type: 'Channel::WebWidget' },
    });

    expect(wrapper.find('[data-cartao="nome-nas-respostas"]').exists()).toBe(
      true
    );
    expect(wrapper.find('[data-cartao="central-de-ajuda"]').exists()).toBe(
      true
    );
    expect(wrapper.find('[data-cartao="escreve-de-novo"]').exists()).toBe(
      false
    );
    expect(wrapper.find('[data-cartao="tecnico"]').exists()).toBe(false);
    expect(wrapper.text()).toContain('APAGAR.FRASE');
    expect(wrapper.find('[data-trocar-de-celular]').exists()).toBe(false);
  });

  it('API de sempre: endereço salvo só por quem cuida das integrações', async () => {
    const caixa = {
      id: 9,
      name: 'API',
      channel_type: 'Channel::Api',
      webhook_url: 'https://exemplo.test/a',
    };
    const { wrapper, atualizar } = montar({
      caixa,
      props: { podeIntegracoes: true, abrirTecnico: true },
    });
    await wrapper
      .get('#ajustes-endereco-da-api')
      .setValue('https://exemplo.test/b');
    await wrapper.get('[data-salvar-endereco]').trigger('click');
    await flushPromises();

    expect(atualizar).toHaveBeenCalledWith({
      id: 9,
      formData: false,
      channel: { webhook_url: 'https://exemplo.test/b' },
    });

    // Quem cuida das integrações salva o endereço mesmo sem poder mudar o resto do canal (update_connection?).
    const soIntegracoes = montar({
      caixa,
      props: { podeMudar: false, podeIntegracoes: true, abrirTecnico: true },
    });
    await soIntegracoes.wrapper
      .get('#ajustes-endereco-da-api')
      .setValue('https://exemplo.test/c');
    await soIntegracoes.wrapper.get('[data-salvar-endereco]').trigger('click');
    await flushPromises();
    expect(soIntegracoes.atualizar).toHaveBeenCalledWith({
      id: 9,
      formData: false,
      channel: { webhook_url: 'https://exemplo.test/c' },
    });

    const semChave = montar({ caixa, props: { abrirTecnico: true } }).wrapper;
    expect(semChave.find('[data-salvar-endereco]').exists()).toBe(false);
    expect(
      semChave.get('#ajustes-endereco-da-api').attributes()
    ).toHaveProperty('readonly');
  });
});
