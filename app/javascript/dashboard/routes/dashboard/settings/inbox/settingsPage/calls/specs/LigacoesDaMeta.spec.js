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

const montar = (providerConfig = {}) =>
  mount(LigacoesDaMeta, {
    props: { inbox: { id: 5, provider_config: providerConfig } },
    global: { stubs: { PedirAjudaAEquipe: true, TextArea: true } },
  });

describe('LigacoesDaMeta (#3669)', () => {
  beforeEach(() => vi.clearAllMocks());

  it('desligadas: explica que a Meta libera e trava o que vem depois da ligação', () => {
    const wrapper = montar();
    expect(wrapper.find('[data-meta-info]').exists()).toBe(true);
    expect(
      wrapper.find('[data-chave-gravar]').attributes('aria-disabled')
    ).toBe('true');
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

  it('a Meta recusou: mostra o motivo dela, "Pedir de novo" e a ajuda', async () => {
    InboxesAPI.enableWhatsappCalling.mockRejectedValue({
      response: { data: { message: 'Número sem verificação da empresa' } },
    });
    const wrapper = montar();
    await wrapper.find('[data-chave-meta]').trigger('click');
    await flushPromises();
    const recusa = wrapper.find('[data-meta-recusou]');
    expect(recusa.exists()).toBe(true);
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

  it('ligadas: pronto, gravar liberado e a mensagem pedindo permissão', () => {
    const wrapper = montar({ calling_enabled: true });
    expect(wrapper.find('[data-meta-pronto]').exists()).toBe(true);
    expect(
      wrapper.find('[data-chave-gravar]').attributes('aria-disabled')
    ).toBeUndefined();
    expect(wrapper.find('[data-meta-permissao]').exists()).toBe(true);
  });
});
