import { flushPromises, shallowMount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { LOCAL_STORAGE_KEYS } from 'dashboard/constants/localStorage';
import { REPLY_EDITOR_MODES } from 'dashboard/components/widgets/WootWriter/constants';
import { escreverOpcao } from 'dashboard/components-next/conversa-canal/opcaoNaResposta';
import { appendSignature } from 'dashboard/helper/editorHelper';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { LocalStorage } from 'shared/helpers/localStorage';
import { emitter } from 'shared/helpers/mitt';
import ReplyBox from '../ReplyBox.vue';

// #3327: a caixa de resposta inteira, com o editor de verdade, quando a pessoa toca numa opção
// da lista que chegou (OpcoesRecebidas emite os dois eventos de `tocar`).
vi.mock('vue-router', () => ({
  useRoute: () => ({ params: { accountId: 1 } }),
  useRouter: () => ({ push: vi.fn() }),
}));

const semMedida = { top: 0, bottom: 0, left: 0, right: 0, width: 0, height: 0 };
Range.prototype.getClientRects = () => [semMedida];
Range.prototype.getBoundingClientRect = () => semMedida;
Element.prototype.scrollIntoView = () => {};

const ASSINATURA = 'Bianca Prado\nLoja Aurora';
const RODAPE = appendSignature('', ASSINATURA, 'Channel::Api').trim();
const lista = id => ({
  id,
  content: 'Como podemos ajudar?',
  message_type: 0,
  content_attributes: { received_options: { kind: 'list', sections: [] } },
});
const conversa = (id, extras = {}) => ({
  id,
  inbox_id: 1,
  can_reply: true,
  status: 'open',
  meta: { sender: { id: 2 } },
  messages: [lista(id * 10)],
  ...extras,
});

let caixa = null;
let loja = null;
const montar = async chat => {
  loja = createStore({
    state: { chat, rascunhos: {}, modo: REPLY_EDITOR_MODES.REPLY },
    mutations: {
      abrir: (s, outra) => {
        s.chat = outra;
      },
      rascunho: (s, { key, message }) => {
        s.rascunhos = { ...s.rascunhos, [key]: message };
      },
      modo: (s, modo) => {
        s.modo = modo;
      },
    },
    actions: {
      'draftMessages/setReplyEditorMode': ({ commit }, { mode }) =>
        commit('modo', mode),
      'draftMessages/set': ({ commit }, dados) => commit('rascunho', dados),
      'draftMessages/delete': ({ commit }, { key }) =>
        commit('rascunho', { key }),
    },
    getters: {
      getSelectedChat: s => s.chat,
      getCurrentUser: () => ({ id: 7, name: 'Bianca', accounts: [] }),
      getCurrentAccountId: () => 1,
      getMessageSignature: () => ASSINATURA,
      getUISettings: () => ({ channel_api_signature_enabled: true }),
      getLastEmailInSelectedChat: () => null,
      'globalConfig/get': () => ({}),
      'globalConfig/isOnChatwootCloud': () => false,
      'globalConfig/isMetaMessageSendingDisabled': () => false,
      'inboxes/getInbox': () => id => ({ id, channel_type: 'Channel::Api' }),
      'inboxes/getWhatsAppTemplates': () => () => [],
      'contacts/getContact': () => () => ({}),
      'draftMessages/get': s => key => s.rascunhos[key] || '',
      'draftMessages/getReplyEditorMode': s => s.modo,
      'accounts/isFeatureEnabledonAccount': () => () => false,
      'accounts/getAccount': () => () => ({}),
      'accounts/getUIFlags': () => ({}),
      getConversationById: s => id => (s.chat.id === id ? s.chat : null),
      'portals/allPortals': () => [],
      'integrations/getUIFlags': () => ({ isFetching: false }),
    },
  });
  caixa = shallowMount(ReplyBox, {
    global: {
      plugins: [loja],
      mocks: { $t: chave => chave },
      stubs: { transition: false, WootMessageEditor: false, Editor: false },
    },
    attachTo: document.body,
  });
  await flushPromises();
};

const tocar = async (mensagem, titulo) => {
  LocalStorage.updateJsonStore(
    LOCAL_STORAGE_KEYS.MESSAGE_REPLY_TO,
    loja.state.chat.id,
    mensagem
  );
  emitter.emit(BUS_EVENTS.TOGGLE_REPLY_TO_MESSAGE, { responder: true });
  await caixa.vm.$nextTick();
  escreverOpcao({ conversa: loja.state.chat.id, mensagem, titulo });
  await flushPromises();
};
const abrir = async chat => {
  loja.commit('abrir', chat);
  await flushPromises();
};
const modo = async valor => {
  caixa.vm.setReplyMode(valor);
  await flushPromises();
};

describe('ReplyBox: opção tocada na lista que chegou (#3327)', () => {
  beforeEach(() => localStorage.clear());
  afterEach(() => caixa.unmount());

  it('com a nota aberta, vai para Responder, cita, escreve a opção e guarda a nota', async () => {
    await montar(conversa(1));
    await modo(REPLY_EDITOR_MODES.NOTE);
    caixa.vm.message = 'Ligar para o cliente às 15h';
    await flushPromises();

    await tocar(10, '1. Vendas');
    expect(caixa.vm.isPrivate).toBe(false);
    expect(caixa.vm.inReplyTo.id).toBe(10);
    expect(caixa.vm.message).toBe('1. Vendas');

    await modo(REPLY_EDITOR_MODES.NOTE);
    expect(caixa.vm.message).toBe('Ligar para o cliente às 15h');
    await modo(REPLY_EDITOR_MODES.REPLY);
    expect(caixa.vm.message).toBe('1. Vendas');
  });

  it('com a nota aberta, o que já estava escrito na resposta também fica', async () => {
    await montar(conversa(1));
    caixa.vm.message = `Oi\n\n${RODAPE}`;
    await flushPromises();
    await modo(REPLY_EDITOR_MODES.NOTE);

    await tocar(10, 'Manter');
    expect(caixa.vm.message).toBe('Oi\n\nManter');
  });

  it('citar uma mensagem pelo menu não tira a pessoa da nota', async () => {
    await montar(conversa(1));
    await modo(REPLY_EDITOR_MODES.NOTE);
    emitter.emit(BUS_EVENTS.TOGGLE_REPLY_TO_MESSAGE, { id: 10 });
    await flushPromises();
    expect(caixa.vm.isPrivate).toBe(true);
  });

  it('trocar de conversa e voltar mantém a opção sem assinatura; a outra conversa tem a dela', async () => {
    const primeira = conversa(1);
    await montar(primeira);
    await tocar(10, '1. Vendas');

    await abrir(conversa(2));
    expect(caixa.vm.message.trim()).toBe(RODAPE);

    await abrir(primeira);
    expect(caixa.vm.message).toBe('1. Vendas');
    expect(caixa.find('.ProseMirror').text()).toBe('1. Vendas');
    expect(caixa.vm.inReplyTo.id).toBe(10);

    await tocar(10, '2. Suporte');
    expect(caixa.vm.message).toBe('2. Suporte');
  });

  it('depois de voltar, fechar a citação ainda traz a assinatura', async () => {
    const primeira = conversa(1);
    await montar(primeira);
    await tocar(10, 'Manter');
    await abrir(conversa(2));
    await abrir(primeira);

    caixa.vm.resetReplyToMessage();
    await flushPromises();
    expect(caixa.vm.message).toBe(`Manter\n\n${RODAPE}`);
  });

  it('com o gravador aberto, a gravação fica e a opção entra quando ele fecha', async () => {
    await montar(conversa(1));
    caixa.vm.toggleAudioRecorder();
    await flushPromises();
    expect(caixa.find('.ProseMirror').exists()).toBe(false);

    await tocar(10, '1. Vendas');
    expect(caixa.vm.isRecordingAudio).toBe(true);
    expect(caixa.vm.inReplyTo.id).toBe(10);

    caixa.vm.toggleAudioRecorder();
    await flushPromises();
    expect(caixa.vm.message).toBe('1. Vendas');
  });

  it('o áudio enviado com a citação não deixa a opção para depois', async () => {
    await montar(conversa(1));
    caixa.vm.toggleAudioRecorder();
    await flushPromises();
    await tocar(10, '1. Vendas');
    caixa.vm.clearMessage();
    await flushPromises();
    expect(caixa.vm.message.trim()).toBe(RODAPE);
  });

  it('enviar limpa a caixa e devolve a assinatura para a mensagem seguinte', async () => {
    await montar(conversa(1));
    await tocar(10, 'Manter');
    caixa.vm.clearMessage();
    await flushPromises();
    expect(caixa.vm.message.trim()).toBe(RODAPE);
    expect(caixa.vm.inReplyTo).toBeUndefined();
  });
});
