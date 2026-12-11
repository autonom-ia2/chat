import { mount, flushPromises } from '@vue/test-utils';
import InboxesAPI from 'dashboard/api/inboxes';
import LigacoesDaMeta from '../LigacoesDaMeta.vue';

// #3669 (telas 20, 28 e 29): pedir as ligações à Meta, esperar a resposta e, se ela recusar, dizer o motivo e o caminho.
const dispatch = vi.fn(() => Promise.resolve());
vi.mock('vuex', () => ({ useStore: () => ({ dispatch }) }));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/api/inboxes', () => ({
  default: {
    enableWhatsappCalling: vi.fn(),
    disableWhatsappCalling: vi.fn(),
    setInboundCalls: vi.fn(),
  },
}));

const montar = (providerConfig = {}, inbox = {}) =>
  mount(LigacoesDaMeta, {
    props: { inbox: { id: 5, ...inbox, provider_config: providerConfig } },
    global: { stubs: { PedirAjudaAEquipe: true, TextArea: true } },
  });

describe('LigacoesDaMeta (#3669)', () => {
  beforeEach(() => vi.clearAllMocks());

  it('desligadas: explica que a Meta libera; o que vem depois da ligação não ocupa a tela', () => {
    const wrapper = montar();
    expect(wrapper.find('[data-meta-info]').exists()).toBe(true);
    expect(wrapper.find('[data-chave-gravar]').exists()).toBe(false);
    expect(wrapper.find('[data-botao-ajustar]').exists()).toBe(false);
    expect(wrapper.find('[data-meta-permissao]').exists()).toBe(false);
  });

  it('pedindo: a chave fica travada e a tela diz que espera a Meta', async () => {
    let responder;
    InboxesAPI.enableWhatsappCalling.mockReturnValue(
      new Promise(r => {
        responder = r;
      })
    );
    const wrapper = montar();
    await wrapper.find('[data-chave-meta]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-meta-pedindo]').exists()).toBe(true);
    expect(wrapper.find('[data-chave-meta]').attributes('aria-disabled')).toBe(
      'true'
    );
    responder({});
    await flushPromises();
    expect(wrapper.find('[data-meta-pedindo]').exists()).toBe(false);
  });

  it('a Meta recusou: não mostra o texto do servidor; dá "Pedir de novo" e a ajuda', async () => {
    InboxesAPI.enableWhatsappCalling.mockRejectedValue({
      response: {
        status: 422,
        data: { message: 'Número sem verificação da empresa' },
      },
    });
    const wrapper = montar();
    await wrapper.find('[data-chave-meta]').trigger('click');
    await flushPromises();
    const recusa = wrapper.find('[data-meta-recusou]');
    expect(recusa.exists()).toBe(true);
    expect(recusa.text()).not.toContain('Número sem verificação');
    expect(wrapper.find('[data-pedir-de-novo]').exists()).toBe(true);
    expect(wrapper.findComponent({ name: 'PedirAjudaAEquipe' }).exists()).toBe(
      true
    );

    InboxesAPI.enableWhatsappCalling.mockResolvedValue({});
    await wrapper.find('[data-pedir-de-novo]').trigger('click');
    await flushPromises();
    expect(InboxesAPI.enableWhatsappCalling).toHaveBeenCalledTimes(2);
    expect(wrapper.find('[data-meta-recusou]').exists()).toBe(false);
  });

  it('ligadas: na frente o pronto; gravar e o pedido de permissão em Ajustar', async () => {
    const wrapper = montar({ calling_enabled: true });
    expect(wrapper.find('[data-frente-texto]').text()).toContain(
      'PRONTO_TITULO'
    );
    expect(wrapper.find('[data-chave-gravar]').exists()).toBe(false);
    await wrapper.find('[data-botao-ajustar]').trigger('click');
    expect(
      wrapper.find('[data-chave-gravar]').attributes('aria-disabled')
    ).toBeUndefined();
    expect(wrapper.find('[data-meta-permissao]').exists()).toBe(true);
  });

  it('pausadas: a frente diz que não tocam aqui e volta a tocar com um toque', async () => {
    InboxesAPI.setInboundCalls.mockResolvedValue({});
    const wrapper = montar(
      { calling_enabled: true },
      { inbound_calls_enabled: false }
    );
    expect(wrapper.find('[data-frente-texto]').text()).toContain(
      'PAUSADAS_ESTADO'
    );
    await wrapper.find('[data-voltar-a-tocar]').trigger('click');
    await flushPromises();
    expect(InboxesAPI.setInboundCalls).toHaveBeenCalledWith(5, true);
    expect(wrapper.find('[data-chave-chegam]').exists()).toBe(false);
  });

  it('desligar a de cima pergunta antes e oferece só pausar as que chegam', async () => {
    InboxesAPI.setInboundCalls.mockResolvedValue({});
    const wrapper = montar({ calling_enabled: true });
    await wrapper.find('[data-chave-meta]').trigger('click');
    expect(wrapper.find('[data-meta-confirmar-desligar]').exists()).toBe(true);
    expect(InboxesAPI.disableWhatsappCalling).not.toHaveBeenCalled();

    await wrapper.find('[data-so-pausar-meta]').trigger('click');
    await flushPromises();
    expect(InboxesAPI.setInboundCalls).toHaveBeenCalledWith(5, false);
    expect(InboxesAPI.disableWhatsappCalling).not.toHaveBeenCalled();
    expect(wrapper.find('[data-meta-confirmar-desligar]').exists()).toBe(false);
  });

  it('sem resposta da Meta: não culpa a Meta, diz que nada mudou e oferece pedir de novo', async () => {
    InboxesAPI.enableWhatsappCalling.mockRejectedValue(new Error('timeout'));
    const wrapper = montar();
    await wrapper.find('[data-chave-meta]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-meta-recusou]').exists()).toBe(false);
    expect(wrapper.find('[data-meta-nao-pediu]').exists()).toBe(true);
    expect(wrapper.find('[data-pedir-de-novo]').exists()).toBe(true);
  });

  it('ligar Gravar e falhar: mostra que não salvou e Tentar de novo, mesmo com Gravar voltando a desligada', async () => {
    dispatch.mockImplementation(acao =>
      acao === 'inboxes/updateInbox'
        ? Promise.reject(new Error('falhou'))
        : Promise.resolve()
    );
    const wrapper = mount(LigacoesDaMeta, {
      props: {
        inbox: {
          id: 5,
          recording_enabled: false,
          provider_config: { calling_enabled: true },
        },
      },
      global: { stubs: { PedirAjudaAEquipe: true, TextArea: true } },
    });
    await wrapper.find('[data-botao-ajustar]').trigger('click');
    await wrapper.find('[data-chave-gravar]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-meta-situacao]').exists()).toBe(true);
    expect(wrapper.find('[data-meta-depois]').text()).toContain(
      'ESCREVER_PRECISA_GRAVAR'
    );
    dispatch.mockImplementation(() => Promise.resolve());
  });
});
