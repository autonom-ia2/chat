import { flushPromises, mount } from '@vue/test-utils';
import { h } from 'vue';
import CrmKanbanAPI from 'dashboard/api/crmKanban';
import {
  ESPERA_DE_QUEM_PASSA,
  trocouDeConversa,
} from 'dashboard/composables/useAoFicar';
import { onCrmSubjectsChangedRemotely } from 'dashboard/routes/dashboard/crm/composables/useCrmConversationStages';
import CrmConversationSubjects from 'dashboard/routes/dashboard/conversation/CrmConversationSubjects.vue';
import CrmReplySubject from '../CrmReplySubject.vue';
import CrmRepasseDoAssunto from '../CrmRepasseDoAssunto.vue';

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (chave, dados) => [chave, dados?.pipeline].filter(Boolean).join(' '),
  }),
}));
vi.mock('dashboard/composables/store', async () => {
  const { ref } = await import('vue');
  return { useMapGetter: () => ref({ id: 7 }) };
});
vi.mock(
  'dashboard/routes/dashboard/crm/composables/useCrmPermissions',
  async () => {
    const { ref } = await import('vue');
    return {
      useCrmPermissions: () => ({
        canViewCrm: ref(true),
        canManageCards: ref(true),
      }),
    };
  }
);

// #3401: a caixa de resposta, o aviso de repasse e o painel juntos, como na conversa aberta.
const Conversa = {
  props: {
    conversationId: { type: Number, required: true },
    painelAberto: { type: Boolean, default: true },
  },
  render() {
    const { conversationId, painelAberto } = this;
    return h('div', [
      h(CrmReplySubject, { conversationId }),
      h(CrmRepasseDoAssunto, { conversationId, assigneeId: 7 }),
      painelAberto &&
        h(CrmConversationSubjects, { conversationId, canManage: true }),
    ]);
  },
};

const resposta = (id, sufixo = '') => ({
  data: {
    payload: [
      { id: id * 10, title: `Assunto ${id}${sufixo}`, current: true },
      { id: id * 10 + 1, title: `Outro ${id}${sufixo}`, current: false },
    ].map(card => ({ ...card, status: 'open', pipeline_name: 'Funil' })),
    repasse: { card_id: id * 10, pipeline_name: `Equipe ${id}${sufixo}` },
  },
});

describe('#3401 assuntos ao trocar de conversa', () => {
  let tela;
  let pedidos;

  const abrir = async id => {
    vi.advanceTimersByTime(500);
    trocouDeConversa();
    await tela.setProps({ conversationId: id });
  };
  const responder = async (indice, corpo) => {
    pedidos[indice].resolve(corpo);
    await flushPromises();
  };
  const pecas = () =>
    [CrmReplySubject, CrmRepasseDoAssunto, CrmConversationSubjects]
      .map(peca => tela.findComponent(peca))
      .filter(peca => peca.exists())
      .map(peca => peca.text());

  beforeEach(() => {
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });
    pedidos = [];
    vi.spyOn(CrmKanbanAPI, 'getConversationCardStages').mockResolvedValue({
      data: { payload: {} },
    });
    vi.spyOn(CrmKanbanAPI, 'getConversationSubjects').mockImplementation(
      id =>
        new Promise(resolve => {
          pedidos.push({ id, resolve });
        })
    );
    trocouDeConversa();
    tela = mount(Conversa, {
      props: { conversationId: 1 },
      global: { stubs: { CrmNewSubjectDialog: true } },
    });
  });

  afterEach(async () => {
    tela.unmount();
    pedidos.forEach(({ resolve }) => resolve({ data: {} }));
    await flushPromises();
    vi.runAllTimers();
    vi.useRealTimers();
    vi.restoreAllMocks();
  });

  it('pede os cards uma vez por abertura e as três peças mostram', async () => {
    expect(pedidos.map(({ id }) => id)).toEqual([1]);
    await responder(0, resposta(1));

    const [caixa, repasse, painel] = pecas();
    expect(caixa).toContain('Assunto 1');
    expect(repasse).toContain('Equipe 1');
    expect(painel).toContain('Assunto 1');
  });

  it('quando os assuntos mudam, pede uma vez e as três peças atualizam', async () => {
    onCrmSubjectsChangedRemotely(1);
    await flushPromises();
    expect(pedidos).toHaveLength(2);

    await responder(1, resposta(1, ' novo'));
    await responder(0, resposta(1, ' velho'));
    const [caixa, repasse, painel] = pecas();
    expect(caixa).toContain('Assunto 1 novo');
    expect(repasse).toContain('Equipe 1 novo');
    expect(painel).toContain('Assunto 1 novo');
  });

  it.each([
    ['recolhido', false],
    ['aberto', true],
  ])(
    'passando rápido com o painel %s, não pede os do meio nem mostra os da conversa que ficou para trás',
    async (_, painelAberto) => {
      await tela.setProps({ painelAberto });
      for (let id = 2; id <= 20; id += 1) {
        // eslint-disable-next-line no-await-in-loop
        await abrir(id);
      }
      expect(pedidos.map(({ id }) => id)).toEqual([1, 2]);

      // A resposta da segunda conversa chega com a vigésima aberta, ainda sem pedido próprio.
      await responder(1, resposta(2));
      expect(tela.text()).not.toContain('Assunto 2');
      expect(tela.text()).not.toContain('Equipe 2');
      expect(tela.text()).not.toContain('SUBJECTS.EMPTY');

      vi.advanceTimersByTime(ESPERA_DE_QUEM_PASSA);
      expect(pedidos.map(({ id }) => id)).toEqual([1, 2, 20]);
      await responder(2, resposta(20));
      pecas().forEach(texto => expect(texto).toContain(' 20'));
    }
  );
});
