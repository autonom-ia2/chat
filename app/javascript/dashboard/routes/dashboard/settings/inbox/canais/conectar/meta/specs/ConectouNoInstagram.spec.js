import { mount, flushPromises } from '@vue/test-utils';
import InboxesAPI from 'dashboard/api/inboxes';
import ConversationAPI from 'dashboard/api/inbox/conversation';
import ConectouNoInstagram from '../ConectouNoInstagram.vue';
import { INSTAGRAM, criarLoja, global } from './apoio';

// #3911 — "O @perfil conectou" e o "Não é este perfil?": só desfaz canal sem conversas, espera o canal sumir da lista e
// abre o Instagram de novo; se não desfaz, a janela diz e dá o tentar de novo.

vi.mock('vue-i18n', async () => {
  const apoio = await import('./apoio');
  return {
    useI18n: () => ({ t: apoio.traduzir, locale: { value: 'pt_BR' } }),
    I18nT: apoio.I18nT,
  };
});

const { rota, replace } = vi.hoisted(() => ({
  rota: {
    name: 'settings_inboxes_quem_atende',
    params: { accountId: '7', inbox_id: '61' },
    query: {},
  },
  replace: vi.fn(),
}));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push: vi.fn(), replace }),
}));
vi.mock('dashboard/api/inboxes', () => ({
  default: { get: vi.fn(), delete: vi.fn() },
}));
vi.mock('dashboard/api/inbox/conversation', () => ({
  default: { meta: vi.fn() },
}));

const DialogFalso = {
  props: ['title'],
  data: () => ({ aberto: false }),
  methods: {
    open() {
      this.aberto = true;
    },
    close() {
      this.aberto = false;
    },
  },
  template: '<div v-if="aberto" data-dialog><h3>{{ title }}</h3><slot /></div>',
};

const conversas = quantas =>
  ConversationAPI.meta.mockResolvedValue({
    data: { meta: { all_count: quantas } },
  });
const estado = {};
// A ordem importa: a lista da loja só se atualiza depois de sair da tela (sem o canal, a tela viraria "não encontrado").
const ordem = [];
const montar = async () => {
  const wrapper = mount(ConectouNoInstagram, {
    props: { caixa: INSTAGRAM },
    global: global(
      criarLoja(estado, { 'inboxes/get': () => ordem.push('loja') }),
      { Dialog: DialogFalso }
    ),
  });
  await flushPromises();
  return wrapper;
};
const passo = wrapper =>
  wrapper.find('[data-trocar-perfil]').attributes('data-passo');
// O canal sai da lista na rodada seguinte; o relógio de mentira pula as esperas de 2 s.
const desfazer = async wrapper => {
  await wrapper.find('[data-desfazer]').trigger('click');
  await vi.runAllTimersAsync();
  await flushPromises();
};

describe('ConectouNoInstagram', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    estado.papel = 'administrator';
    replace.mockClear();
    replace.mockImplementation(() => {
      ordem.push('saiu');
      return Promise.resolve();
    });
    ordem.length = 0;
    InboxesAPI.delete.mockReset();
    InboxesAPI.get.mockReset();
    ConversationAPI.meta.mockReset();
  });
  afterEach(() => {
    vi.useRealTimers();
  });

  it('diz qual perfil conectou', async () => {
    conversas(0);
    const wrapper = await montar();
    expect(wrapper.find('[data-conexao="conectou"]').exists()).toBe(true);
    expect(wrapper.text()).toContain('O @lojaexemplo conectou');
    expect(wrapper.find('[data-nao-e-este]').text()).toBe('Não é este perfil?');
  });

  it('sem saber se há conversas, o "Não é este perfil?" não aparece', async () => {
    ConversationAPI.meta.mockRejectedValue(new Error('rede'));
    const wrapper = await montar();
    expect(wrapper.find('[data-nao-e-este]').exists()).toBe(false);
  });

  it('quem não é administrador não vê o desfazer: a contagem dela pode não ver as conversas', async () => {
    estado.papel = 'agent';
    conversas(0);
    const wrapper = await montar();
    expect(wrapper.text()).toContain('O @lojaexemplo conectou');
    expect(wrapper.find('[data-nao-e-este]').exists()).toBe(false);
    expect(ConversationAPI.meta).not.toHaveBeenCalled();
  });

  it('desfaz, espera o canal sumir e abre o Instagram de novo', async () => {
    conversas(0);
    InboxesAPI.delete.mockResolvedValue({});
    InboxesAPI.get
      .mockResolvedValueOnce({ data: { payload: [INSTAGRAM] } })
      .mockResolvedValue({ data: { payload: [] } });
    const wrapper = await montar();
    await wrapper.find('[data-nao-e-este]').trigger('click');
    expect(wrapper.find('[data-dialog] h3').text()).toBe(
      'Entrar com outro perfil?'
    );
    expect(wrapper.find('[data-dialog]').text()).toContain('Trocar de conta');
    await desfazer(wrapper);
    expect(InboxesAPI.delete).toHaveBeenCalledWith(61);
    expect(InboxesAPI.get).toHaveBeenCalledTimes(2);
    expect(replace).toHaveBeenCalledWith({
      name: 'settings_inboxes_page_channel',
      params: { accountId: '7', sub_page: 'instagram' },
      query: { de_novo: '1' },
    });
    await flushPromises();
    expect(ordem).toEqual(['saiu', 'loja']);
  });

  it('com conversas, não desfaz: explica e leva ao suporte', async () => {
    conversas(3);
    const wrapper = await montar();
    await wrapper.find('[data-nao-e-este]').trigger('click');
    expect(passo(wrapper)).toBe('tem-conversas');
    expect(wrapper.find('[data-dialog] h3').text()).toBe(
      'O @lojaexemplo já recebeu conversas aqui'
    );
    expect(wrapper.find('[data-desfazer]').exists()).toBe(false);
    expect(wrapper.find('[data-pedir-ajuda]').attributes('data-motivo')).toBe(
      'PERFIL_ERRADO'
    );
  });

  it('a conversa que chega com a janela aberta impede o desfazer', async () => {
    conversas(0);
    const wrapper = await montar();
    await wrapper.find('[data-nao-e-este]').trigger('click');
    conversas(1);
    await desfazer(wrapper);
    expect(InboxesAPI.delete).not.toHaveBeenCalled();
    expect(passo(wrapper)).toBe('tem-conversas');
  });

  it('o canal que demora a sair: avisa, não apaga de novo e continua conferindo até poder entrar de novo', async () => {
    conversas(0);
    InboxesAPI.delete.mockResolvedValue({});
    InboxesAPI.get.mockResolvedValue({ data: { payload: [INSTAGRAM] } });
    const wrapper = await montar();
    await wrapper.find('[data-nao-e-este]').trigger('click');
    await wrapper.find('[data-desfazer]').trigger('click');
    await vi.advanceTimersByTimeAsync(32000);
    expect(passo(wrapper)).toBe('desfazendo');
    expect(wrapper.find('[data-demorando]').text()).toContain(
      'Pode esperar aqui: a tela segue sozinha quando terminar.'
    );
    await vi.advanceTimersByTimeAsync(3 * 60 * 1000);
    await flushPromises();
    expect(passo(wrapper)).toBe('ainda-apagando');
    expect(wrapper.find('[data-ainda-apagando]').text()).toContain(
      'A conexão ainda está sendo desfeita'
    );
    expect(wrapper.find('[data-desfazer]').exists()).toBe(false);
    expect(wrapper.find('[data-ficar]').exists()).toBe(false);
    expect(InboxesAPI.delete).toHaveBeenCalledTimes(1);
    expect(replace).not.toHaveBeenCalled();
    // Fechou e abriu de novo: continua dizendo que está saindo, sem apagar outra vez.
    await wrapper.find('[data-nao-e-este]').trigger('click');
    expect(passo(wrapper)).toBe('ainda-apagando');

    // Minutos depois o canal sai: a janela diz que já dá, sem abrir o Instagram sozinha.
    InboxesAPI.get.mockResolvedValue({ data: { payload: [] } });
    await vi.advanceTimersByTimeAsync(10000);
    await flushPromises();
    expect(passo(wrapper)).toBe('apagou');
    expect(wrapper.find('[data-apagou]').text()).toContain(
      'Agora é só entrar no Instagram com o perfil certo.'
    );
    expect(replace).not.toHaveBeenCalled();
    await wrapper.find('[data-entrar-de-novo]').trigger('click');
    expect(replace).toHaveBeenCalledWith(
      expect.objectContaining({ query: { de_novo: '1' } })
    );
  });

  it('quem sai da tela no meio da espera não é levado ao Instagram', async () => {
    conversas(0);
    InboxesAPI.delete.mockResolvedValue({});
    InboxesAPI.get.mockResolvedValue({ data: { payload: [INSTAGRAM] } });
    const wrapper = await montar();
    await wrapper.find('[data-nao-e-este]').trigger('click');
    await wrapper.find('[data-desfazer]').trigger('click');
    await vi.advanceTimersByTimeAsync(4000);
    InboxesAPI.get.mockResolvedValue({ data: { payload: [] } });
    wrapper.unmount();
    await vi.runAllTimersAsync();
    expect(replace).not.toHaveBeenCalled();
  });

  it('o apagar recusado também vira "não deu"', async () => {
    conversas(0);
    InboxesAPI.delete.mockRejectedValue(new Error('403'));
    const wrapper = await montar();
    await wrapper.find('[data-nao-e-este]').trigger('click');
    await desfazer(wrapper);
    expect(passo(wrapper)).toBe('nao-desfez');
    expect(InboxesAPI.get).not.toHaveBeenCalled();
    // A janela não tem X: "Ficar com este" continua sendo a saída depois do erro.
    expect(wrapper.find('[data-ficar]').exists()).toBe(true);
  });
});
