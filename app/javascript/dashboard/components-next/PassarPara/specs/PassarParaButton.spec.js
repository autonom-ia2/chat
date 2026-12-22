import { mount, flushPromises, config } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import { createStore } from 'vuex';
import enCrm from 'dashboard/i18n/locale/en/crm.json';

// #1593 — "Passar para…": só com a Fase 2 na conta; o selo e a origem vêm do servidor quando a pessoa abre o botão;
// a recusa vira linguagem simples pelo código.
const api = vi.hoisted(() => ({ quemPodeReceber: vi.fn(), passar: vi.fn() }));
vi.mock('dashboard/api/passarPara', () => ({ default: api }));
const setCurrentChatAssignee = vi.hoisted(() => vi.fn());
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    name: 'Dialog',
    setup(_, { expose }) {
      expose({ open: () => {}, close: () => {} });
    },
    template:
      '<dialog data-janela open><slot /><slot name="footer" /></dialog>',
  },
}));
vi.mock('next/avatar/Avatar.vue', () => ({
  default: { name: 'Avatar', template: '<span />' },
}));

const { default: PassarParaButton } = await import('../PassarParaButton.vue');

const defaultPlugins = config.global.plugins;
beforeAll(() => {
  // O jsdom não tem scrollBy.
  Element.prototype.scrollBy = vi.fn();
  config.global.plugins = [];
});
afterAll(() => {
  delete Element.prototype.scrollBy;
  config.global.plugins = defaultPlugins;
});

const ANA = { id: 7, name: 'Ana Souza', thumbnail: '' };
const BRUNO = { id: 8, name: 'Bruno Lima', thumbnail: '' };

const retrato = (extra = {}) => ({
  fase2: true,
  sem_robo: false,
  pessoas: [ANA, BRUNO],
  agentes: [{ id: 4, name: 'Lia', com_a_conversa: false }],
  com_ia: null,
  origem: null,
  ...extra,
});

const COM_A_LIA = {
  assignee: { id: 90, name: 'Lia' },
  assignee_type: 'AgentBot',
};

const montar = (
  meta = { assignee: ANA, assignee_type: 'User' },
  { fase2 = true } = {}
) => {
  const store = createStore({
    getters: {
      getCurrentUser: () => ANA,
      getCurrentAccountId: () => 1,
      'accounts/getAccount': () => () => ({ autonomia_agents_fase2: fase2 }),
    },
    actions: {
      setCurrentChatAssignee,
    },
  });
  const i18n = createI18n({
    legacy: false,
    locale: 'en',
    messages: { en: enCrm },
  });
  return mount(PassarParaButton, {
    props: { conversation: { id: 31, inbox_id: 2, meta } },
    global: { plugins: [store, i18n] },
  });
};

describe('PassarParaButton', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    api.quemPodeReceber.mockResolvedValue({ data: retrato() });
  });

  it('sem a Fase 2 na conta: nem botão nem pedido ao servidor', async () => {
    // Arrange / Act
    const wrapper = montar(COM_A_LIA, { fase2: false });
    await flushPromises();

    // Assert
    expect(wrapper.find('[data-passar-para]').exists()).toBe(false);
    expect(api.quemPodeReceber).not.toHaveBeenCalled();
  });

  it('abrir a conversa não pede nada ao servidor, nem com um robô nela', async () => {
    // Arrange / Act
    const wrapper = montar(COM_A_LIA);
    await flushPromises();

    // Assert
    expect(wrapper.find('[data-passar-para]').exists()).toBe(true);
    expect(api.quemPodeReceber).not.toHaveBeenCalled();
    expect(wrapper.find('[data-com-ia]').exists()).toBe(false);
  });

  it('com a Lia na conversa: selo "passed by" e "Give back to" no topo', async () => {
    // Arrange
    api.quemPodeReceber.mockResolvedValue({
      data: retrato({
        com_ia: { id: 4, name: 'Lia' },
        origem: {
          tipo: 'pessoa',
          id: 7,
          name: 'Ana Souza',
          pode_receber: true,
        },
        agentes: [{ id: 4, name: 'Lia', com_a_conversa: true }],
      }),
    });

    // Act
    const wrapper = montar(COM_A_LIA);
    await flushPromises();
    await wrapper.find('[data-passar-para]').trigger('click');
    await flushPromises();

    // Assert
    expect(wrapper.find('[data-com-ia]').text()).toContain(
      'With Lia · passed by Ana'
    );
    expect(wrapper.find('[data-devolver]').text()).toContain(
      'Give back to Ana'
    );
    expect(wrapper.findAll('[data-opcao-pessoa]')).toHaveLength(1);
  });

  it('origem que não pode mais receber: sem "Give back to"', async () => {
    // Arrange
    api.quemPodeReceber.mockResolvedValue({
      data: retrato({
        com_ia: { id: 4, name: 'Lia' },
        origem: {
          tipo: 'pessoa',
          id: 7,
          name: 'Ana Souza',
          pode_receber: false,
        },
      }),
    });

    // Act
    const wrapper = montar(COM_A_LIA);
    await wrapper.find('[data-passar-para]').trigger('click');
    await flushPromises();

    // Assert
    expect(wrapper.find('[data-devolver]').exists()).toBe(false);
  });

  it('passada por robô de outro sistema: "external agent", sem "Give back to"', async () => {
    // Arrange
    api.quemPodeReceber.mockResolvedValue({
      data: retrato({
        com_ia: { id: 4, name: 'Lia' },
        origem: {
          tipo: 'ia',
          classe: 'AgentBot',
          id: 3,
          name: 'Gabriela',
          pode_receber: false,
        },
      }),
    });

    // Act
    const wrapper = montar(COM_A_LIA);
    await wrapper.find('[data-passar-para]').trigger('click');
    await flushPromises();

    // Assert
    expect(wrapper.find('[data-com-ia]').text()).toContain(
      'With Lia · passed by external agent Gabriela'
    );
    expect(wrapper.find('[data-devolver]').exists()).toBe(false);
  });

  it('passa para a Lia com tipo "ia" e o id do agente', async () => {
    // Arrange
    api.passar.mockResolvedValue({
      data: retrato({ com_ia: { id: 4, name: 'Lia' } }),
    });
    const wrapper = montar();
    await wrapper.find('[data-passar-para]').trigger('click');
    await flushPromises();

    // Act
    await wrapper.find('[data-opcao-ia] input').setValue(true);
    await wrapper.find('[data-confirmar]').trigger('click');
    await flushPromises();

    // Assert
    expect(api.passar).toHaveBeenCalledWith(31, { tipo: 'ia', id: 4 });
    expect(wrapper.find('[data-com-ia]').text()).toContain('Lia');
  });

  it('recusa do servidor vira a frase do código', async () => {
    // Arrange
    api.passar.mockRejectedValue({
      response: { data: { codigo: 'nao_atende_cliente' } },
    });
    const wrapper = montar();
    await wrapper.find('[data-passar-para]').trigger('click');
    await flushPromises();

    // Act
    await wrapper.find('[data-opcao-ia] input').setValue(true);
    await wrapper.find('[data-confirmar]').trigger('click');
    await flushPromises();

    // Assert
    expect(wrapper.find('[data-recusa]').text()).toBe(
      'Lia is paused. Choose another person or another agent.'
    );
  });

  it('código desconhecido: a frase genérica', async () => {
    // Arrange
    api.passar.mockRejectedValue(new Error('rede'));
    const wrapper = montar();
    await wrapper.find('[data-passar-para]').trigger('click');
    await flushPromises();

    // Act
    await wrapper.findAll('[data-opcao-pessoa] input')[1].setValue(true);
    await wrapper.find('[data-confirmar]').trigger('click');
    await flushPromises();

    // Assert
    expect(wrapper.find('[data-recusa]').text()).toBe(
      'Could not pass it right now. Try again.'
    );
  });

  // #1140 (correção 5): a lista vem do servidor, já com a regra de quem pode receber.
  it('lista só as pessoas que o servidor diz que podem receber', async () => {
    // Arrange: Bruno é da caixa, mas o servidor não o oferece (só vê as dele).
    api.quemPodeReceber.mockResolvedValue({
      data: retrato({ pessoas: [ANA] }),
    });
    const wrapper = montar({ assignee: null, assignee_type: null });

    // Act
    await wrapper.find('[data-passar-para]').trigger('click');
    await flushPromises();

    // Assert
    const nomes = wrapper.findAll('[data-opcao-pessoa]').map(o => o.text());
    expect(nomes).toHaveLength(1);
    expect(nomes[0]).toContain('Ana Souza');
    expect(wrapper.text()).not.toContain('Bruno Lima');
  });

  it('sem resposta do servidor: diz que não deu e oferece tentar de novo', async () => {
    // Arrange
    api.quemPodeReceber.mockRejectedValueOnce(new Error('falhou'));
    const wrapper = montar({ assignee: null, assignee_type: null });

    // Act
    await wrapper.find('[data-passar-para]').trigger('click');
    await flushPromises();

    // Assert
    expect(wrapper.find('[data-falhou-ao-ler]').text()).toContain(
      'Could not see who can receive right now.'
    );
    expect(wrapper.find('[data-opcao-pessoa]').exists()).toBe(false);

    await wrapper.find('[data-falhou-ao-ler] button').trigger('click');
    await flushPromises();
    expect(wrapper.findAll('[data-opcao-pessoa]')).toHaveLength(2);
  });

  it('a janela rola, e a confirmação, a recusa e os botões ficam no rodapé preso, fora da lista', async () => {
    // Arrange
    api.passar.mockRejectedValue({
      response: { data: { codigo: 'nao_atende_cliente' } },
    });
    const wrapper = montar();
    await wrapper.find('[data-passar-para]').trigger('click');
    await flushPromises();
    const rodape = wrapper.find('[data-rodape]');

    // Assert
    expect(wrapper.find('[data-janela]').attributes()).toHaveProperty(
      'overflow-y-auto'
    );
    expect(rodape.classes()).toEqual(
      expect.arrayContaining(['[@media(min-height:20rem)]:sticky', 'bottom-0'])
    );
    // Sem escolha não há botão apagado: a instrução está no topo da janela.
    expect(rodape.find('[data-confirmar]').exists()).toBe(false);

    // Act
    await wrapper.find('[data-opcao-ia] input').setValue(true);
    expect(rodape.find('[role="status"] [data-confirmacao]').exists()).toBe(
      true
    );
    expect(rodape.find('[data-confirmar]').exists()).toBe(true);
    await wrapper.find('[data-confirmar]').trigger('click');
    await flushPromises();

    // Assert
    expect(rodape.find('[data-recusa]').exists()).toBe(true);

    // Act: escolher outro tira a recusa de antes
    await wrapper
      .find('[data-opcao-pessoa] input:not(:disabled)')
      .setValue(true);
    await flushPromises();

    // Assert
    expect(rodape.find('[data-recusa]').exists()).toBe(false);
  });

  describe('a lista atrás do rodapé', () => {
    const medir = (elemento, top, bottom) => {
      elemento.getBoundingClientRect = () => ({ top, bottom });
    };
    // O rodapé começa em 200: a primeira pessoa está à vista, a segunda e a Lia estão atrás dele.
    const abrirNaTelaBaixa = async () => {
      const wrapper = montar({ assignee: null });
      await wrapper.find('[data-passar-para]').trigger('click');
      await flushPromises();
      const janela = wrapper.find('dialog').element;
      janela.scrollBy = vi.fn();
      medir(janela, 0, 300);
      medir(wrapper.find('[data-rodape]').element, 200, 300);
      const [ana, bruno] = wrapper.findAll('[data-opcao-pessoa]');
      const lia = wrapper.find('[data-opcao-ia]');
      medir(ana.element, 100, 150);
      medir(bruno.element, 180, 230);
      medir(lia.element, 260, 310);
      window.dispatchEvent(new Event('resize'));
      await flushPromises();
      return { wrapper, janela, ana, bruno, lia };
    };

    it('diz quantas opções estão escondidas, e o botão rola a lista', async () => {
      const { wrapper, janela, bruno } = await abrirNaTelaBaixa();
      const verMais = wrapper.find('[data-ver-mais]');

      expect(verMais.text()).toBe('See 2 more');
      const foco = vi.spyOn(bruno.find('input').element, 'focus');
      await verMais.trigger('click');

      expect(janela.scrollBy).toHaveBeenCalled();
      // Pelo teclado, o foco segue para a primeira que estava escondida.
      expect(foco).toHaveBeenCalled();
    });

    it('depois da recusa, continua dizendo quantas opções estão escondidas', async () => {
      const { wrapper, ana } = await abrirNaTelaBaixa();
      api.passar.mockRejectedValueOnce(new Error('rede'));
      await ana.find('input').setValue(true);
      await wrapper.find('[data-confirmar]').trigger('click');
      await flushPromises();

      expect(wrapper.find('[data-recusa]').exists()).toBe(true);
      expect(wrapper.find('[data-ver-mais]').exists()).toBe(true);
    });

    it('rola só o que falta para a escolhida aparecer', async () => {
      const { janela, ana, bruno } = await abrirNaTelaBaixa();

      await ana.find('input').setValue(true);
      await flushPromises();
      expect(janela.scrollBy).not.toHaveBeenCalled();

      await bruno.find('input').setValue(true);
      await flushPromises();
      expect(janela.scrollBy).toHaveBeenCalledWith({ top: 46 });
    });

    // Ana é escolhida e recusada; a releitura da lista só chega quando o teste chamar `chegou`.
    const recusarComReleituraLenta = async (wrapper, ana) => {
      let chegou;
      api.passar.mockRejectedValueOnce(new Error('rede'));
      api.quemPodeReceber.mockReturnValueOnce(
        new Promise(resolve => {
          chegou = () => resolve({ data: retrato() });
        })
      );
      await ana.find('input').setValue(true);
      await wrapper.find('[data-confirmar]').trigger('click');
      await flushPromises();
      return chegou;
    };

    it('quem já escolheu outro não perde o lugar quando a releitura chega', async () => {
      const { wrapper, ana, bruno } = await abrirNaTelaBaixa();
      const chegou = await recusarComReleituraLenta(wrapper, ana);
      await bruno.find('input').setValue(true);
      const foco = vi.spyOn(ana.find('input').element, 'focus');

      chegou();
      await flushPromises();

      expect(foco).not.toHaveBeenCalled();
      expect(bruno.find('input').element.checked).toBe(true);
    });

    it('a releitura de uma abertura antiga não mexe no foco da nova', async () => {
      const { wrapper, ana } = await abrirNaTelaBaixa();
      const chegou = await recusarComReleituraLenta(wrapper, ana);
      await wrapper.find('[data-passar-para]').trigger('click');
      await flushPromises();
      const foco = vi.spyOn(
        wrapper.find('[data-opcao-pessoa] input').element,
        'focus'
      );

      chegou();
      await flushPromises();

      expect(foco).not.toHaveBeenCalled();
    });

    it('o segundo clique de um clique duplo não troca a pessoa escolhida', async () => {
      const { wrapper, ana, bruno } = await abrirNaTelaBaixa();
      // Fora do documento, o clique não marca a opção.
      document.body.append(wrapper.element);
      api.passar.mockResolvedValueOnce({ data: retrato() });
      const clicar = (opcao, detail) =>
        opcao
          .find('input')
          .element.dispatchEvent(
            new MouseEvent('click', { detail, bubbles: true, cancelable: true })
          );

      // A lista rolou no primeiro clique, e o segundo cai em Bruno.
      clicar(ana, 1);
      clicar(bruno, 2);
      await flushPromises();
      await wrapper.find('[data-confirmar]').trigger('click');
      await flushPromises();

      expect(api.passar).toHaveBeenLastCalledWith(
        expect.anything(),
        expect.objectContaining({ id: Number(ana.find('input').element.value) })
      );
      wrapper.unmount();
    });
  });

  it('recusa e a releitura falha: a recusa e a lista de antes ficam na tela', async () => {
    // Arrange
    api.passar.mockRejectedValue({
      response: { data: { codigo: 'nao_atende_cliente' } },
    });
    const wrapper = montar();
    await wrapper.find('[data-passar-para]').trigger('click');
    await flushPromises();
    api.quemPodeReceber.mockRejectedValueOnce(new Error('rede'));

    // Act
    await wrapper.find('[data-opcao-ia] input').setValue(true);
    await wrapper.find('[data-confirmar]').trigger('click');
    await flushPromises();

    // Assert
    expect(wrapper.find('[data-recusa]').text()).toBe(
      'Lia is paused. Choose another person or another agent.'
    );
    expect(wrapper.find('[data-falhou-ao-ler]').exists()).toBe(false);
    expect(wrapper.findAll('[data-opcao-pessoa]')).toHaveLength(2);
  });

  it('resposta sem a lista de pessoas conta como falha, não como "ninguém"', async () => {
    // Arrange
    const { pessoas, ...semPessoas } = retrato();
    api.quemPodeReceber.mockResolvedValueOnce({ data: semPessoas });
    const wrapper = montar({ assignee: null, assignee_type: null });

    // Act
    await wrapper.find('[data-passar-para]').trigger('click');
    await flushPromises();

    // Assert
    expect(pessoas).toHaveLength(2);
    expect(wrapper.find('[data-falhou-ao-ler]').exists()).toBe(true);
  });

  // #2882: o robô de outro sistema ligado à caixa entra na lista da IA, e escolhê-lo devolve a conversa a ele.
  describe('robô da caixa', () => {
    const NINA = { id: 6, name: 'Nina', com_a_conversa: false };

    it('aparece na lista da IA, mesmo sem agente de IA nosso', async () => {
      // Arrange
      api.quemPodeReceber.mockResolvedValue({
        data: retrato({ agentes: [], robos: [NINA] }),
      });
      const wrapper = montar();

      // Act
      await wrapper.find('[data-passar-para]').trigger('click');
      await flushPromises();

      // Assert
      const opcoes = wrapper.findAll('[data-opcao-ia]');
      expect(opcoes).toHaveLength(1);
      expect(opcoes[0].text()).toContain('Nina');
      expect(opcoes[0].text()).toContain('External agent');
    });

    it('passa com tipo "robo" e põe o robô na conversa sem reler o servidor', async () => {
      // Arrange
      api.quemPodeReceber.mockResolvedValue({
        data: retrato({ agentes: [], robos: [NINA] }),
      });
      api.passar.mockResolvedValue({
        data: retrato({
          agentes: [],
          robos: [{ ...NINA, com_a_conversa: true }],
        }),
      });
      const wrapper = montar();
      await wrapper.find('[data-passar-para]').trigger('click');
      await flushPromises();

      // Act
      await wrapper.find('[data-opcao-ia] input').setValue(true);
      expect(wrapper.find('[data-confirmacao]').text()).toBe(
        'Nina takes over the conversation and you leave it.'
      );
      await wrapper.find('[data-confirmar]').trigger('click');
      await flushPromises();

      // Assert
      expect(api.passar).toHaveBeenCalledWith(31, { tipo: 'robo', id: 6 });
      expect(setCurrentChatAssignee).toHaveBeenCalledWith(expect.anything(), {
        conversationId: 31,
        assignee: { id: 6, name: 'Nina' },
        assigneeType: 'AgentBot',
      });
      expect(api.quemPodeReceber).toHaveBeenCalledTimes(1);
    });

    it('robô que saiu da caixa: a frase da recusa com o nome dele', async () => {
      // Arrange
      api.quemPodeReceber.mockResolvedValue({
        data: retrato({ agentes: [], robos: [NINA] }),
      });
      api.passar.mockRejectedValue({
        response: { data: { codigo: 'robo_fora_da_caixa' } },
      });
      const wrapper = montar();
      await wrapper.find('[data-passar-para]').trigger('click');
      await flushPromises();

      // Act
      await wrapper.find('[data-opcao-ia] input').setValue(true);
      await wrapper.find('[data-confirmar]').trigger('click');
      await flushPromises();

      // Assert
      expect(wrapper.find('[data-recusa]').text()).toBe(
        'Nina is no longer connected to this inbox. Choose someone else.'
      );
    });
  });
});
