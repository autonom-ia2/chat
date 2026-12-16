import { mount, flushPromises } from '@vue/test-utils';
import InboxesAPI from 'dashboard/api/inboxes';
import ConversationAPI from 'dashboard/api/inbox/conversation';
import ConectouNaMeta from '../ConectouNaMeta.vue';
import { canalSaindo, esquecerCanalSaindo } from '../canalSaindo';
import { INSTAGRAM, PAGINA, criarLoja, global } from './apoio';

// #3911 — "O @perfil conectou" e o "Não é este perfil?": só desfaz canal sem conversas e entrega a espera a Quem
// atende (`canalSaindo`); se não desfaz, a janela diz e dá o tentar de novo.

vi.mock('vue-i18n', async () => {
  const apoio = await import('./apoio');
  return {
    useI18n: () => ({ t: apoio.traduzir, locale: { value: 'pt_BR' } }),
    I18nT: apoio.I18nT,
  };
});

vi.mock('dashboard/api/inboxes', () => ({
  default: { delete: vi.fn() },
}));
vi.mock('dashboard/api/inbox/conversation', () => ({
  default: { meta: vi.fn() },
}));

const DialogFalso = {
  props: ['title', 'disableClose'],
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
const montar = async (caixa = INSTAGRAM) => {
  const wrapper = mount(ConectouNaMeta, {
    props: { caixa },
    global: global(criarLoja(estado), { Dialog: DialogFalso }),
  });
  await flushPromises();
  return wrapper;
};
const passo = wrapper =>
  wrapper.find('[data-trocar-perfil]').attributes('data-passo');
const desfazer = async wrapper => {
  await wrapper.find('[data-desfazer]').trigger('click');
  await flushPromises();
};

describe('ConectouNaMeta', () => {
  beforeEach(() => {
    estado.papel = 'administrator';
    esquecerCanalSaindo(INSTAGRAM.id);
    InboxesAPI.delete.mockReset();
    ConversationAPI.meta.mockReset();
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

  it('desfaz e marca o canal como saindo, com a janela travada enquanto o pedido não responde', async () => {
    conversas(0);
    let aceitar;
    InboxesAPI.delete.mockReturnValue(
      new Promise(resolve => {
        aceitar = resolve;
      })
    );
    const wrapper = await montar();
    await wrapper.find('[data-nao-e-este]').trigger('click');
    expect(wrapper.find('[data-dialog] h3').text()).toBe(
      'Entrar com outro perfil?'
    );
    expect(wrapper.find('[data-dialog]').text()).toContain('Trocar de conta');
    await desfazer(wrapper);
    expect(passo(wrapper)).toBe('desfazendo');
    expect(wrapper.findComponent(DialogFalso).props('disableClose')).toBe(true);
    expect(canalSaindo(INSTAGRAM.id)).toBeNull();
    aceitar({});
    await flushPromises();
    expect(InboxesAPI.delete).toHaveBeenCalledTimes(1);
    expect(InboxesAPI.delete).toHaveBeenCalledWith(61);
    expect(canalSaindo(INSTAGRAM.id)).toMatchObject({
      caixa: INSTAGRAM,
      saiu: false,
    });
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

  it('o apagar recusado também vira "não deu"', async () => {
    conversas(0);
    InboxesAPI.delete.mockRejectedValue(new Error('403'));
    const wrapper = await montar();
    await wrapper.find('[data-nao-e-este]').trigger('click');
    await desfazer(wrapper);
    expect(passo(wrapper)).toBe('nao-desfez');
    expect(canalSaindo(INSTAGRAM.id)).toBeNull();
    // A janela não tem X: "Ficar com este" continua sendo a saída depois do erro.
    expect(wrapper.find('[data-ficar]').exists()).toBe(true);
  });

  it('o canal que já não existe conta como desfeito: a resposta do pedido anterior se perdeu', async () => {
    conversas(0);
    InboxesAPI.delete.mockRejectedValue({ response: { status: 404 } });
    const wrapper = await montar();
    await wrapper.find('[data-nao-e-este]').trigger('click');
    await desfazer(wrapper);
    expect(canalSaindo(INSTAGRAM.id)).not.toBeNull();
  });

  it('o 404 da contagem não conta como desfeito: nada foi pedido', async () => {
    conversas(0);
    const wrapper = await montar();
    await wrapper.find('[data-nao-e-este]').trigger('click');
    ConversationAPI.meta.mockRejectedValue({ response: { status: 404 } });
    await desfazer(wrapper);
    expect(passo(wrapper)).toBe('nao-desfez');
    expect(InboxesAPI.delete).not.toHaveBeenCalled();
    expect(canalSaindo(INSTAGRAM.id)).toBeNull();
  });

  it('Facebook: fala da Página, e a dica do "Editar acesso" fica para a tela seguinte', async () => {
    conversas(0);
    const wrapper = await montar(PAGINA);
    expect(wrapper.text()).toContain('A Página Loja Exemplo conectou');
    expect(wrapper.find('[data-nao-e-este]').text()).toBe('Não é esta Página?');
    await wrapper.find('[data-nao-e-este]').trigger('click');
    await flushPromises();
    const janela = wrapper.find('[data-dialog]').text();
    expect(janela).toContain('A Página Loja Exemplo sai daqui');
    expect(janela).not.toContain('Editar acesso');
  });
});
