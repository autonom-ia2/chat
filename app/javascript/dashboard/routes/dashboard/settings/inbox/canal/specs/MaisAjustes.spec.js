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
// #3762: a query muda por teste (?apagar=1 vem do aviso do mesmo número).
const rota = { params: { accountId: '1', inboxId: '9' }, query: {} };
vi.mock('vue-router', () => ({
  useRouter: () => ({ push, currentRoute: { value: rota } }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
const mostrarCaixa = vi.fn();
vi.mock('dashboard/api/inboxes', () => ({
  default: { show: (...args) => mostrarCaixa(...args) },
}));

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
  attachTo,
} = {}) => {
  const atualizar = updateInbox || vi.fn();
  const apagarFoto = vi.fn();
  const store = createStore({
    getters: {
      'portals/allPortals': () => portais,
      getCurrentUser: () => ({ name: 'Ana Souza' }),
      'accounts/getAccount': () => () => ({ id: 1, name: 'Loja Exemplo' }),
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
    attachTo,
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
  afterEach(() => vi.unstubAllGlobals());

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
    // A opção marcada diz que não salvou, e o aviso diz o que não salvou e o que continua valendo.
    expect(cartao.find('[data-opcao="true"] [data-nao-salvo]').exists()).toBe(
      true
    );
    expect(cartao.get('[data-erro-ao-salvar]').text()).toContain(
      'SALVO.NAO_SALVOU'
    );
    expect(cartao.get('[data-erro-ao-salvar]').text()).toContain(
      '"valendo":"CANAIS_DE_ATENDIMENTO.CANAL.MAIS_AJUSTES.ESCREVE_DE_NOVO.NOVA"'
    );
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

  it('nome: o Salvar só aparece com mudança, não salva nome vazio e manda só o nome', async () => {
    const { wrapper, atualizar } = montar();
    const campo = wrapper.get('[data-nome-do-canal]');
    expect(wrapper.find('[data-salvar-nome]').exists()).toBe(false);

    await campo.setValue('  ');
    await wrapper.get('[data-salvar-nome]').trigger('click');
    expect(wrapper.find('[data-nome-vazio]').exists()).toBe(true);
    expect(atualizar).not.toHaveBeenCalled();

    await campo.setValue('Vendas');
    await wrapper.get('[data-salvar-nome]').trigger('click');
    await flushPromises();
    expect(atualizar).toHaveBeenCalledWith({
      id: 9,
      formData: false,
      name: 'Vendas',
    });
  });

  it('foto salva ao escolher, e Desfazer traz a de antes', async () => {
    URL.createObjectURL = vi.fn(() => 'blob:foto');
    URL.revokeObjectURL = vi.fn();
    vi.stubGlobal(
      'fetch',
      vi.fn(() =>
        Promise.resolve({
          ok: true,
          blob: () => Promise.resolve(new Blob(['a'], { type: 'image/png' })),
        })
      )
    );
    const { wrapper, atualizar } = montar({
      caixa: { ...CAIXA, avatar_url: 'https://exemplo.test/foto.png' },
    });
    const entrada = wrapper.get('[data-entrada-da-foto]');
    const arquivo = new File(['x'], 'foto.png', { type: 'image/png' });
    Object.defineProperty(entrada.element, 'files', { value: [arquivo] });
    await entrada.trigger('change');
    await flushPromises();

    expect(atualizar).toHaveBeenCalledWith({ id: 9, avatar: arquivo });
    expect(wrapper.get('[data-foto] img').attributes('src')).toBe('blob:foto');
    expect(wrapper.find('[data-salvar-nome]').exists()).toBe(false);

    await wrapper.get('[data-foto-salva] [data-desfazer]').trigger('click');
    await flushPromises();
    const [volta] = atualizar.mock.calls.at(-1);
    expect(volta.avatar).toBeInstanceOf(File);
    expect(volta.avatar).not.toBe(arquivo);
    expect(wrapper.find('[data-foto-salva] [data-desfeito]').exists()).toBe(
      true
    );
  });

  it('tirar a foto: sai na hora com Desfazer; sem cópia da foto, pede confirmação', async () => {
    URL.createObjectURL = vi.fn(() => 'blob:copia');
    URL.revokeObjectURL = vi.fn();
    vi.stubGlobal(
      'fetch',
      vi.fn(() =>
        Promise.resolve({
          ok: true,
          blob: () => Promise.resolve(new Blob(['a'], { type: 'image/png' })),
        })
      )
    );
    const comFoto = { ...CAIXA, avatar_url: 'https://exemplo.test/foto.png' };
    const { wrapper, atualizar, apagarFoto } = montar({ caixa: comFoto });

    await wrapper.get('[data-tirar-foto]').trigger('click');
    await flushPromises();
    expect(apagarFoto).toHaveBeenCalledWith(9);
    expect(wrapper.find('[data-foto] img').exists()).toBe(false);
    await wrapper.get('[data-foto-salva] [data-desfazer]').trigger('click');
    await flushPromises();
    expect(atualizar.mock.calls.at(-1)[0].avatar).toBeInstanceOf(File);
    expect(wrapper.get('[data-foto] img').attributes('src')).toBe('blob:copia');

    vi.stubGlobal(
      'fetch',
      vi.fn(() => Promise.reject(new Error('sem rede')))
    );
    const outro = montar({ caixa: comFoto });
    await outro.wrapper.get('[data-tirar-foto]').trigger('click');
    await flushPromises();
    expect(outro.apagarFoto).not.toHaveBeenCalled();
    await outro.wrapper.get('[data-manter-foto]').trigger('click');
    expect(outro.wrapper.find('[data-confirmar-tirar-foto]').exists()).toBe(
      false
    );

    await outro.wrapper.get('[data-tirar-foto]').trigger('click');
    await flushPromises();
    await outro.wrapper.get('[data-tirar-foto-sem-volta]').trigger('click');
    await flushPromises();
    expect(outro.apagarFoto).toHaveBeenCalledWith(9);
    expect(outro.wrapper.find('[data-foto-salva] [data-salvo]').exists()).toBe(
      true
    );
    expect(
      outro.wrapper.find('[data-foto-salva] [data-desfazer]').exists()
    ).toBe(false);
  });

  it('trocar a foto sem cópia da de antes pede confirmação', async () => {
    URL.createObjectURL = vi.fn(() => 'blob:nova');
    URL.revokeObjectURL = vi.fn();
    vi.stubGlobal(
      'fetch',
      vi.fn(() => Promise.reject(new Error('sem rede')))
    );
    const { wrapper, atualizar } = montar({
      caixa: { ...CAIXA, avatar_url: 'https://exemplo.test/foto.png' },
    });
    const entrada = wrapper.get('[data-entrada-da-foto]');
    const arquivo = new File(['x'], 'foto.png', { type: 'image/png' });
    Object.defineProperty(entrada.element, 'files', { value: [arquivo] });
    await entrada.trigger('change');
    await flushPromises();

    expect(atualizar).not.toHaveBeenCalled();
    expect(wrapper.find('[data-confirmar-tirar-foto]').exists()).toBe(true);
    await wrapper.get('[data-tirar-foto-sem-volta]').trigger('click');
    await flushPromises();
    expect(atualizar).toHaveBeenCalledWith({ id: 9, avatar: arquivo });
  });

  it('nome da empresa: o que se digita durante o envio fica no campo', async () => {
    let soltar;
    const atualizar = vi.fn(
      () =>
        new Promise(resolver => {
          soltar = resolver;
        })
    );
    const { wrapper } = montar({
      caixa: { id: 9, name: 'Mail', channel_type: 'Channel::Email' },
      updateInbox: atualizar,
    });
    const campo = wrapper.get('[data-nome-da-empresa]');
    await campo.setValue('Loja');
    await wrapper.get('[data-salvar-empresa]').trigger('click');
    await campo.setValue('Loja Centro');
    soltar();
    await flushPromises();

    expect(campo.element.value).toBe('Loja Centro');
    expect(wrapper.find('[data-salvar-empresa]').exists()).toBe(true);
  });

  it('"Usar" que falha: um caminho só, e o campo editado volta a ter Salvar', async () => {
    const atualizar = vi.fn(() => Promise.reject(new Error('fora do ar')));
    const { wrapper } = montar({
      caixa: { id: 9, name: 'Mail', channel_type: 'Channel::Email' },
      updateInbox: atualizar,
    });
    await wrapper.get('[data-usar-nome-da-conta]').trigger('click');
    await flushPromises();

    expect(
      wrapper.find('[data-empresa-da-conta] [data-tentar-de-novo]').exists()
    ).toBe(true);
    expect(wrapper.find('[data-salvar-empresa]').exists()).toBe(false);

    await wrapper.get('[data-nome-da-empresa]').setValue('Loja Exemplo ');
    expect(wrapper.find('[data-salvar-empresa]').exists()).toBe(true);
  });

  it('a cópia da foto de antes vem do original, pelo próprio painel', async () => {
    URL.createObjectURL = vi.fn(() => 'blob:nova');
    URL.revokeObjectURL = vi.fn();
    const buscar = vi.fn(() =>
      Promise.resolve({
        ok: true,
        blob: () => Promise.resolve(new Blob(['a'], { type: 'image/png' })),
      })
    );
    vi.stubGlobal('fetch', buscar);
    const { wrapper } = montar({
      caixa: {
        ...CAIXA,
        avatar_url:
          'https://painel.test/rails/active_storage/representations/redirect/ID-ASSINADO/VARIACAO/logo%20loja.png',
      },
    });
    await wrapper.get('[data-tirar-foto]').trigger('click');
    await flushPromises();

    expect(String(buscar.mock.calls[0][0])).toBe(
      `${window.location.origin}/rails/active_storage/blobs/proxy/ID-ASSINADO/logo%20loja.png`
    );

    // Foto de fora do ActiveStorage: o endereço segue como está.
    const externa = montar({
      caixa: { ...CAIXA, avatar_url: 'https://fotos.test/perfil.png' },
    });
    await externa.wrapper.get('[data-tirar-foto]').trigger('click');
    await flushPromises();
    expect(String(buscar.mock.calls.at(-1)[0])).toBe(
      'https://fotos.test/perfil.png'
    );
  });

  it('chat do site: Desfazer do "Usar" devolve o topo de antes, e rascunho no meio do envio fica', async () => {
    let soltar;
    const atualizar = vi.fn(
      () =>
        new Promise(resolver => {
          soltar = resolver;
        })
    );
    const { wrapper } = montar({
      caixa: {
        id: 9,
        name: 'Atendimento',
        business_name: 'Loja',
        channel_type: 'Channel::WebWidget',
      },
      updateInbox: atualizar,
    });
    const empresa = wrapper.get('[data-nome-da-empresa]');
    const topo = wrapper.get('[data-nome-do-canal]');
    await empresa.setValue('');
    await wrapper.get('[data-usar-nome-da-conta]').trigger('click');
    await topo.setValue('Atendimento Online');
    soltar();
    await flushPromises();
    expect(atualizar).toHaveBeenLastCalledWith({
      id: 9,
      formData: false,
      business_name: 'Loja Exemplo',
      name: 'Loja Exemplo',
    });
    expect(topo.element.value).toBe('Atendimento Online');

    await topo.setValue('Loja Exemplo');
    await wrapper
      .get('[data-empresa-da-conta] [data-desfazer]')
      .trigger('click');
    soltar();
    await flushPromises();
    expect(atualizar).toHaveBeenLastCalledWith({
      id: 9,
      formData: false,
      business_name: 'Loja',
      name: 'Atendimento',
    });
    expect(topo.element.value).toBe('Atendimento');
  });

  it('chat do site: rascunho no topo igual a um nome antigo não é apagado pelo "Usar"', async () => {
    const { wrapper, atualizar } = montar({
      caixa: {
        id: 9,
        name: 'Suporte',
        business_name: '',
        channel_type: 'Channel::WebWidget',
      },
    });
    const topo = wrapper.get('[data-nome-do-canal]');
    await topo.setValue('Atendimento');
    await wrapper.get('[data-usar-nome-da-conta]').trigger('click');
    await flushPromises();
    expect(atualizar).toHaveBeenLastCalledWith({
      id: 9,
      formData: false,
      business_name: 'Loja Exemplo',
      name: 'Loja Exemplo',
    });
    expect(topo.element.value).toBe('Atendimento');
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

  it('na frente nome, foto e o nome que o cliente vê; o resto em Mais opções, recolhido, dizendo o que vale hoje', async () => {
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
    expect(
      wrapper
        .find('#ajustes-opcoes [data-cartao="nome-nas-respostas"]')
        .exists()
    ).toBe(false);
    expect(wrapper.find('[data-cartao="nome-nas-respostas"]').isVisible()).toBe(
      true
    );
    const resumo = wrapper.findAll('[data-resumo-opcao]').map(r => r.text());
    expect(resumo).toEqual([
      'CANAIS_DE_ATENDIMENTO.CANAL.MAIS_AJUSTES.OPCOES.RESUMO_CENTRAL|{"central":"CANAIS_DE_ATENDIMENTO.CANAL.MAIS_AJUSTES.CENTRAL_DE_AJUDA.NENHUMA"}',
    ]);
    await botao.trigger('click');
    expect(botao.attributes('aria-expanded')).toBe('true');
  });

  it('nome da empresa vazio: um toque usa o nome da conta, e Desfazer volta', async () => {
    const { wrapper, atualizar } = montar({
      caixa: { id: 9, name: 'Site', channel_type: 'Channel::WebWidget' },
    });
    const campo = wrapper.get('[data-nome-da-empresa]');

    await wrapper.get('[data-usar-nome-da-conta]').trigger('click');
    await flushPromises();
    // No chat do site, o topo do chat leva o mesmo nome.
    expect(atualizar).toHaveBeenCalledWith({
      id: 9,
      formData: false,
      business_name: 'Loja Exemplo',
      name: 'Loja Exemplo',
    });
    expect(campo.element.value).toBe('Loja Exemplo');
    expect(wrapper.get('[data-nome-do-canal]').element.value).toBe(
      'Loja Exemplo'
    );
    expect(wrapper.find('[data-salvar-empresa]').exists()).toBe(false);
    expect(wrapper.find('[data-usar-nome-da-conta]').exists()).toBe(false);

    await wrapper
      .get('[data-empresa-da-conta] [data-desfazer]')
      .trigger('click');
    await flushPromises();
    expect(atualizar).toHaveBeenLastCalledWith({
      id: 9,
      formData: false,
      business_name: null,
      name: 'Site',
    });
    expect(campo.element.value).toBe('');
    expect(wrapper.get('[data-nome-do-canal]').element.value).toBe('Site');
  });

  describe('vindo do aviso do mesmo número (?apagar=1, #3762)', () => {
    afterEach(() => {
      rota.query = {};
    });

    it('o Apagar já aparece em foco, em destaque e com o porquê', async () => {
      rota.query = { apagar: '1' };
      const { wrapper } = montar({ attachTo: document.body });
      await flushPromises();
      const cartao = wrapper.find('[data-cartao="apagar"]');
      expect(cartao.classes()).toContain('ring-2');
      expect(cartao.find('[data-apagar-mesmo-numero]').text()).toBe(
        'CANAIS_DE_ATENDIMENTO.CANAL.MAIS_AJUSTES.APAGAR.MESMO_NUMERO'
      );
      expect(document.activeElement).toBe(
        cartao.find('[data-apagar-canal]').element
      );
      wrapper.unmount();
    });

    it('outro canal na mesma tela: o destaque não vai junto', async () => {
      rota.query = { apagar: '1' };
      const { wrapper } = montar();
      await flushPromises();
      await wrapper.setProps({ inbox: { ...CAIXA, id: 10, name: 'Outro' } });
      const cartao = wrapper.find('[data-cartao="apagar"]');
      expect(cartao.classes()).not.toContain('ring-2');
      expect(cartao.find('[data-apagar-mesmo-numero]').exists()).toBe(false);
    });

    it('quem só vê não tem o Apagar, nem com o pedido no endereço', async () => {
      rota.query = { apagar: '1' };
      const { wrapper } = montar({ props: { podeMudar: false } });
      await flushPromises();
      expect(wrapper.find('[data-cartao="apagar"]').exists()).toBe(false);
    });

    it('sem o pedido no endereço, nada muda no Apagar', async () => {
      const { wrapper } = montar();
      await flushPromises();
      const cartao = wrapper.find('[data-cartao="apagar"]');
      expect(cartao.classes()).not.toContain('ring-2');
      expect(cartao.find('[data-apagar-mesmo-numero]').exists()).toBe(false);
    });
  });

  it('quem só pode ver lê tudo, sem salvar nem apagar', () => {
    const { wrapper } = montar({ props: { podeMudar: false } });

    // Quem só vê lê o valor como texto, não num campo travado.
    expect(wrapper.find('[data-nome-do-canal]').exists()).toBe(false);
    expect(wrapper.get('[data-nome-do-canal-texto]').text()).toBe(CAIXA.name);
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

  it('apagar fica no fim, discreto: o botão e a frase, sem link concorrendo', () => {
    const { wrapper } = montar();
    const apagar = wrapper.get('[data-cartao="apagar"]');

    expect(apagar.text()).toContain('APAGAR.FRASE');
    expect(apagar.find('[data-trocar-de-celular]').exists()).toBe(false);
    expect(apagar.find('[data-apagar-canal]').exists()).toBe(true);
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

  describe('quem conectou o Instagram e o Telegram (#3717)', () => {
    const INSTAGRAM = {
      id: 9,
      name: 'Instagram Loja',
      channel_type: 'Channel::Instagram',
      provider_name: 'lojaexemplo',
    };
    const conta = wrapper => wrapper.get('[data-conta]').text();
    const quem = wrapper => wrapper.find('[data-quem-ligou]');

    beforeEach(() => mostrarCaixa.mockReset());

    it('mostra a conta e quem conectou, lido da caixa aberta', async () => {
      mostrarCaixa.mockResolvedValue({
        data: {
          quem_conectou: {
            em: '2026-10-02T12:00:00Z',
            nome: 'Bruno Lima',
            na_equipe: true,
          },
        },
      });
      const { wrapper } = montar({ caixa: INSTAGRAM });
      await flushPromises();

      expect(mostrarCaixa).toHaveBeenCalledWith(9);
      expect(wrapper.find('[data-cartao="tecnico"]').exists()).toBe(true);
      expect(conta(wrapper)).toBe('@lojaexemplo');
      expect(quem(wrapper).text()).toContain('TECNICO.INSTAGRAM.POR');
      expect(quem(wrapper).text()).toContain('Bruno Lima');
    });

    it('quem saiu da conta não ganha nome', async () => {
      mostrarCaixa.mockResolvedValue({
        data: {
          quem_conectou: {
            em: '2026-10-02T12:00:00Z',
            nome: null,
            na_equipe: false,
          },
        },
      });
      const { wrapper } = montar({ caixa: INSTAGRAM });
      await flushPromises();

      expect(quem(wrapper).text()).toContain('TECNICO.INSTAGRAM.POR_QUEM_SAIU');
      expect(quem(wrapper).text()).not.toContain('pessoa');
    });

    it('canal antigo, sem o dado, ou leitura que falhou: só a conta', async () => {
      mostrarCaixa.mockResolvedValueOnce({ data: { quem_conectou: null } });
      const antigo = montar({ caixa: INSTAGRAM }).wrapper;
      await flushPromises();
      expect(conta(antigo)).toBe('@lojaexemplo');
      expect(quem(antigo).exists()).toBe(false);

      mostrarCaixa.mockRejectedValueOnce(new Error('rede'));
      const falhou = montar({ caixa: INSTAGRAM }).wrapper;
      await flushPromises();
      expect(conta(falhou)).toBe('@lojaexemplo');
      expect(quem(falhou).exists()).toBe(false);
    });

    it('Telegram: o robô, no masculino, e o código guardado', async () => {
      mostrarCaixa.mockResolvedValue({
        data: {
          quem_conectou: {
            em: '2026-10-02T12:00:00Z',
            nome: 'Bruno Lima',
            na_equipe: true,
          },
        },
      });
      const { wrapper } = montar({
        caixa: {
          id: 9,
          name: 'Telegram Loja',
          channel_type: 'Channel::Telegram',
          bot_name: 'loja_bot',
        },
      });
      await flushPromises();

      expect(quem(wrapper).text()).toContain('TECNICO.TELEGRAM.POR');
      expect(conta(wrapper)).toBe('@loja_bot');
      expect(wrapper.text()).toContain('TECNICO.TELEGRAM.CODIGO_GUARDADO');
    });

    it('trocou de caixa antes da resposta: a da caixa anterior não vale', async () => {
      let responderAntiga;
      mostrarCaixa
        .mockReturnValueOnce(
          new Promise(resolve => {
            responderAntiga = resolve;
          })
        )
        .mockResolvedValueOnce({ data: { quem_conectou: null } });
      const { wrapper } = montar({ caixa: INSTAGRAM });
      await wrapper.setProps({
        inbox: { ...INSTAGRAM, id: 10, provider_name: 'outraloja' },
      });
      await flushPromises();
      responderAntiga({
        data: {
          quem_conectou: {
            em: '2026-10-02T12:00:00Z',
            nome: 'Bruno Lima',
            na_equipe: true,
          },
        },
      });
      await flushPromises();

      expect(mostrarCaixa).toHaveBeenLastCalledWith(10);
      expect(conta(wrapper)).toBe('@outraloja');
      expect(quem(wrapper).exists()).toBe(false);
    });

    it('outros canais não perguntam quem conectou', async () => {
      montar();
      await flushPromises();

      expect(mostrarCaixa).not.toHaveBeenCalled();
    });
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
