import { flushPromises, shallowMount } from '@vue/test-utils';
import { ref } from 'vue';
import { createStore } from 'vuex';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import ContactAPI from 'dashboard/api/contacts';
import { esquecerConferencia } from 'dashboard/components-next/painel-do-contato/conferirNome';
import ConversationHeader from '../ConversationHeader.vue';

// #4260 — tocar no nome abre os dados do contato; o número da conversa continua copiando, em botão separado.
const { largura, configuracoes, atualizar, pode } = vi.hoisted(() => ({
  pode: { editar: true },
  largura: { valor: 900 },
  configuracoes: { valor: {} },
  atualizar: vi.fn(),
}));
vi.mock('vue-router', () => ({
  useRoute: () => ({ params: {}, name: 'inbox_conversation' }),
}));
vi.mock('@vueuse/core', async original => ({
  ...(await original()),
  useElementSize: () => ({ width: ref(largura.valor) }),
}));
vi.mock('shared/helpers/clipboard', () => ({ copyTextToClipboard: vi.fn() }));
vi.mock('dashboard/api/contacts', () => ({
  default: { nomeNoWhatsapp: vi.fn() },
}));
vi.mock('dashboard/composables/useRelationshipPermissions', () => ({
  useRelationshipPermissions: () => ({
    canManageRelationshipRecords: ref(pode.editar),
  }),
}));
vi.mock('dashboard/components-next/painel-do-contato/usePainelNovo', () => ({
  usePainelNovo: () => ref(true),
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/useInbox', () => ({
  useInbox: () => ({ isAWebWidgetInbox: ref(false) }),
}));
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({
    uiSettings: ref(configuracoes.valor),
    updateUISettings: atualizar,
  }),
}));
vi.mock('dashboard/composables/useCanOperateConversation', () => ({
  useCanOperateConversation: () => ref(true),
}));
vi.mock('dashboard/components-next/conversa-canal/usePeleDaConversa', () => ({
  usePeleDoTopo: () => ref(''),
}));
vi.mock(
  'dashboard/components-next/conversa-canal/instagram/useConversaDoInstagram',
  () => ({ useTopoDoInstagram: () => ref('') })
);

const CONVERSA = {
  id: 42,
  inbox_id: 1,
  status: 'open',
  meta: { sender: { id: 9 } },
};

const guardarNome = vi.fn();
const nomeAtual = ref('Loja do Tonho');
const montar = ({ aberto = false, largo = 900 } = {}) => {
  largura.valor = largo;
  configuracoes.valor = { is_contact_sidebar_open: aberto };
  const store = createStore({
    actions: { 'contacts/guardarNome': (_, dados) => guardarNome(dados) },
    getters: {
      getSelectedChat: () => CONVERSA,
      getCurrentAccountId: () => 1,
      'contacts/getContact': () => () => ({ id: 9, name: nomeAtual.value }),
      'inboxes/getInbox': () => () => ({ id: 1 }),
      'inboxes/getInboxes': () => [{ id: 1 }],
    },
  });
  return shallowMount(ConversationHeader, {
    props: { chat: CONVERSA },
    global: { plugins: [store], directives: { tooltip: {} } },
  });
};
const nome = wrapper =>
  wrapper.findAll('button').find(b => b.text() === 'Loja do Tonho');

beforeEach(() => {
  vi.clearAllMocks();
  esquecerConferencia();
  pode.editar = true;
  nomeAtual.value = 'Loja do Tonho';
  ContactAPI.nomeNoWhatsapp.mockResolvedValue({
    data: { payload: { id: 9, name: 'Marina Duarte' } },
  });
});

it('ao abrir a conversa, confere o nome com o WhatsApp e mostra o que voltou', async () => {
  montar();
  await flushPromises();
  expect(ContactAPI.nomeNoWhatsapp).toHaveBeenCalledWith(9, 42);
  expect(guardarNome).toHaveBeenCalledWith({ id: 9, name: 'Marina Duarte' });
});

it('quem não pode editar não consulta; resposta de antes de alguém mexer no nome não vale', async () => {
  pode.editar = false;
  montar();
  expect(ContactAPI.nomeNoWhatsapp).not.toHaveBeenCalled();

  pode.editar = true;
  montar();
  esquecerConferencia();
  await flushPromises();
  expect(ContactAPI.nomeNoWhatsapp).toHaveBeenCalledTimes(1);
  expect(guardarNome).not.toHaveBeenCalled();
});

it('outra pessoa desfez enquanto o servidor respondia: o nome desfeito não volta', async () => {
  montar();
  nomeAtual.value = 'Tonho';
  await flushPromises();
  expect(ContactAPI.nomeNoWhatsapp).toHaveBeenCalledTimes(1);
  expect(guardarNome).not.toHaveBeenCalled();
});

it('tocar no nome, ou em qualquer ponto do bloco, abre o painel uma vez', async () => {
  const wrapper = montar();
  await nome(wrapper).trigger('click');
  expect(atualizar).toHaveBeenCalledTimes(1);
  expect(atualizar.mock.calls[0][0].is_contact_sidebar_open).toBe(true);

  await wrapper.find('[data-abrir-painel]').trigger('click');
  expect(atualizar).toHaveBeenCalledTimes(2);
});

it('com o painel aberto, tocar no nome não fecha', async () => {
  const wrapper = montar({ aberto: true });
  await nome(wrapper).trigger('click');
  expect(atualizar).not.toHaveBeenCalled();
});

it('o número copia sem abrir o painel', async () => {
  const wrapper = montar();
  await wrapper
    .findAll('button')
    .find(b => b.text() === '#42')
    .trigger('click');
  expect(copyTextToClipboard).toHaveBeenCalledWith('42');
  expect(atualizar).not.toHaveBeenCalled();
});

it('com a coluna estreita, "Passar para..." encolhe para caber', () => {
  const compacto = largo =>
    montar({ largo })
      .findComponent({ name: 'PassarParaButton' })
      .props('compacto');
  expect([compacto(523), compacto(900)]).toEqual([true, false]);
});
