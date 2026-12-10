import {
  enableAutoUnmount,
  flushPromises,
  shallowMount,
} from '@vue/test-utils';
import { REPLY_EDITOR_MODES } from 'dashboard/components/widgets/WootWriter/constants';
import { nextTick } from 'vue';
import { createStore } from 'vuex';
import { LOCAL_STORAGE_KEYS } from 'dashboard/constants/localStorage';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { LocalStorage } from 'shared/helpers/localStorage';
import { emitter } from 'shared/helpers/mitt';
import ReplyBox from '../ReplyBox.vue';
import AttachmentsPreview from '../../AttachmentsPreview.vue';
import WhatsappTemplates from '../WhatsappTemplates/Modal.vue';
import JanelaDeEmojis from 'dashboard/components-next/emoji/JanelaDeEmojis.vue';
import {
  ANOTAR_LIGACAO,
  ESCREVER_PARA_O_CLIENTE,
} from 'dashboard/components-next/conversa-canal/ligacao/ligacao';

// #2113: a conversa do Instagram com a cara do Direct vem da MessagesView (provide);
// aqui ela fica desligada, como sem a tela, e cada teste do Instagram a liga.
const conversaDoInstagram = vi.hoisted(() => ({ ligada: false }));
vi.mock(
  'dashboard/components-next/conversa-canal/instagram/useConversaDoInstagram',
  async original => {
    const { computed } = await import('vue');
    return {
      ...(await original()),
      useInstagramDaConversa: () => ({
        ligado: computed(() => conversaDoInstagram.ligada),
        fuso: computed(() => undefined),
        contato: computed(() => null),
      }),
    };
  }
);

// #3328: o envio direto sem rede; cada teste decide quando e como a subida termina.
const subidas = vi.hoisted(() => []);
vi.mock('activestorage', async original => ({
  ...(await original()),
  DirectUpload: class {
    constructor(file, url, aviso) {
      Object.assign(this, { file, url, aviso });
    }

    create(terminou) {
      subidas.push({ ...this, terminou });
    }
  },
}));

// Caixa de um teste não responde ao colar do outro.
enableAutoUnmount(afterEach);

const CHANNELS = [
  { name: 'WhatsApp Cloud', inbox: { channel_type: 'Channel::Whatsapp' } },
  {
    name: 'Twilio WhatsApp',
    inbox: { channel_type: 'Channel::TwilioSms', medium: 'whatsapp' },
  },
  { name: 'API', inbox: { channel_type: 'Channel::Api' } },
  { name: 'Instagram', inbox: { channel_type: 'Channel::Instagram' } },
  { name: 'TikTok', inbox: { channel_type: 'Channel::Tiktok' } },
  { name: 'Facebook', inbox: { channel_type: 'Channel::FacebookPage' } },
  { name: 'Line', inbox: { channel_type: 'Channel::Line' } },
  { name: 'Telegram', inbox: { channel_type: 'Channel::Telegram' } },
  { name: 'Email', inbox: { channel_type: 'Channel::Email' } },
  { name: 'Web widget', inbox: { channel_type: 'Channel::WebWidget' } },
];

const exemptFromMessagingWindow = name =>
  ['WhatsApp Cloud', 'Twilio WhatsApp', 'API'].includes(name);

const REPLIABLE = {
  id: 1,
  inbox_id: 1,
  can_reply: true,
  status: 'open',
  meta: { sender: { id: 2 } },
  messages: [],
};

const buildStore = ({
  inbox,
  chat,
  templates,
  drafts = {},
  inboxes,
  isMetaMessageSendingDisabled = false,
  features = [],
  globalConfig = {},
  uiSettings = {},
  signature = '',
  lastEmail = null,
}) =>
  createStore({
    state: {
      conta: 1,
      chat: { ...REPLIABLE, ...chat },
      replyEditorMode: REPLY_EDITOR_MODES.REPLY,
      drafts: { ...drafts },
    },
    mutations: {
      selectChat: (s, c) => {
        s.chat = c;
      },
      setReplyEditorMode: (s, mode) => {
        s.replyEditorMode = mode;
      },
      setDraft: (s, { key, message }) => {
        s.drafts = { ...s.drafts, [key]: message };
      },
    },
    actions: {
      'draftMessages/setReplyEditorMode': ({ commit }, { mode }) =>
        commit('setReplyEditorMode', mode),
      'draftMessages/set': ({ commit }, payload) => commit('setDraft', payload),
      'draftMessages/delete': ({ commit }, { key }) =>
        commit('setDraft', { key }),
    },
    getters: {
      getSelectedChat: s => s.chat,
      getCurrentUser: () => ({ id: 7, name: 'Agent', accounts: [] }),
      getCurrentAccountId: s => s.conta,
      getMessageSignature: () => signature,
      getUISettings: () => uiSettings,
      getLastEmailInSelectedChat: () => lastEmail,
      'globalConfig/get': () => globalConfig,
      'globalConfig/isMetaMessageSendingDisabled': () =>
        isMetaMessageSendingDisabled,
      'inboxes/getInbox': () => inboxId => ({
        id: inboxId,
        ...(inboxes?.[inboxId] || inbox),
      }),
      'inboxes/getWhatsAppTemplates': () => () => templates,
      'contacts/getContact': () => () => ({}),
      'draftMessages/get': s => key => s.drafts[key] || '',
      'draftMessages/getReplyEditorMode': s => s.replyEditorMode,
      'accounts/isFeatureEnabledonAccount': () => (_conta, flag) =>
        features.includes(flag),
      getConversationById: s => id => (s.chat.id === id ? s.chat : null),
      'accounts/getAccount': () => () => ({}),
      'portals/allPortals': () => [],
      'integrations/getUIFlags': () => ({ isFetching: false }),
    },
  });

const mountWith = ({
  inbox,
  chat,
  templates = [{ name: 'greeting' }],
  drafts,
  inboxes,
  isMetaMessageSendingDisabled,
  stubs = {},
  attachTo,
  features,
  globalConfig,
  uiSettings,
  signature,
  lastEmail,
}) => {
  const store = buildStore({
    inbox,
    chat,
    templates,
    drafts,
    inboxes,
    isMetaMessageSendingDisabled,
    features,
    globalConfig,
    uiSettings,
    signature,
    lastEmail,
  });
  const wrapper = shallowMount(ReplyBox, {
    global: {
      plugins: [store],
      mocks: { $t: key => key },
      // The bottom panel sits inside a <Transition>, which shallowMount stubs
      // without rendering its children.
      stubs: { transition: false, ...stubs },
    },
    attachTo,
  });
  return { wrapper, store };
};

const topPanel = wrapper =>
  wrapper.findComponent({ name: 'ReplyTopPanel' }).props();
const bottomPanel = wrapper =>
  wrapper.findComponent({ name: 'ReplyBottomPanel' }).props();
const editor = wrapper =>
  wrapper.findComponent({ name: 'WootMessageEditor' }).props();

// #1895: a janela de emojis de verdade, aberta pelo botão do rosto da barra de baixo.
const REAL_EMOJI_WINDOW = {
  ReplyBottomPanel: false,
  NextButton: false,
  Button: false,
  JanelaDeEmojis: false,
  TeleportWithDirection: { template: '<div><slot /></div>' },
};
const mountWithEmojiWindow = () =>
  mountWith({
    inbox: { channel_type: 'Channel::Whatsapp' },
    stubs: REAL_EMOJI_WINDOW,
    attachTo: document.body,
  }).wrapper;
const faceButton = wrapper => wrapper.find('[data-emoji-da-resposta]');
const emojiWindow = () => document.querySelector('[data-janela-de-emojis]');

describe('ReplyBox', () => {
  describe('emoji window opened by the face button (#1895)', () => {
    let wrapper;

    beforeEach(() => {
      wrapper = mountWithEmojiWindow();
    });

    afterEach(() => {
      wrapper.unmount();
      document.body.innerHTML = '';
    });

    it('opens on a real click and inserts the chosen emoji', async () => {
      expect(emojiWindow()).toBeNull();
      await faceButton(wrapper).trigger('click');
      expect(emojiWindow()).not.toBeNull();

      const emoji = emojiWindow().querySelector('.grid button');
      emoji.click();
      await nextTick();
      expect(editor(wrapper).updateSelectionWith).toBe(
        emoji.textContent.trim()
      );
    });

    it('anchors on the bottom bar that holds the face button', async () => {
      await faceButton(wrapper).trigger('click');
      const janela = wrapper.findComponent(JanelaDeEmojis);
      expect(janela.props('ancora').classList.contains('left-wrap')).toBe(true);
      expect(janela.props('ancora').contains(faceButton(wrapper).element)).toBe(
        true
      );
    });

    it('closes on a click outside', async () => {
      await faceButton(wrapper).trigger('click');
      document.body.dispatchEvent(
        new PointerEvent('pointerdown', { bubbles: true })
      );
      document.body.click();
      await nextTick();
      expect(emojiWindow()).toBeNull();
    });

    it('closes on a second click on the face button, without reopening', async () => {
      await faceButton(wrapper).trigger('click');
      faceButton(wrapper).element.dispatchEvent(
        new PointerEvent('pointerdown', { bubbles: true })
      );
      await faceButton(wrapper).trigger('click');
      await nextTick();
      expect(emojiWindow()).toBeNull();
      expect(wrapper.vm.showEmojiPicker).toBe(false);
    });

    it('closes on Escape pressed anywhere and gives the focus back', async () => {
      faceButton(wrapper).element.focus();
      await faceButton(wrapper).trigger('click');
      await nextTick();
      expect(document.activeElement.matches('[data-buscar-emoji]')).toBe(true);

      document.dispatchEvent(
        new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })
      );
      await nextTick();
      expect(emojiWindow()).toBeNull();
      expect(document.activeElement).toBe(faceButton(wrapper).element);
    });

    it('closes when the copilot takes over the bottom bar', async () => {
      await faceButton(wrapper).trigger('click');
      wrapper.vm.copilot.showEditor.value = true;
      await nextTick();
      expect(wrapper.vm.showEmojiPicker).toBe(false);
    });
  });

  describe('Instagram incident restriction', () => {
    it('opens in note mode and restores only the private-note draft', async () => {
      const { wrapper, store } = mountWith({
        inbox: { channel_type: 'Channel::Instagram' },
        isMetaMessageSendingDisabled: true,
        drafts: {
          'draft-1-REPLY': 'unsent public reply',
          'draft-1-NOTE': 'incident note',
        },
      });
      await nextTick();

      expect(topPanel(wrapper).mode).toBe(REPLY_EDITOR_MODES.NOTE);
      expect(topPanel(wrapper).isReplyRestricted).toBe(true);
      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(true);
      expect(editor(wrapper).editorId).toBe('draft-1-NOTE');
      expect(wrapper.vm.message).toBe('incident note');
      expect(store.getters['draftMessages/getReplyEditorMode']).toBe(
        REPLY_EDITOR_MODES.NOTE
      );
      expect(store.getters['draftMessages/get']('draft-1-REPLY')).toBe(
        'unsent public reply'
      );
    });

    it('preserves draft ownership when switching to a restricted conversation', async () => {
      const drafts = {
        'draft-1-REPLY': 'conversation A reply',
        'draft-1-NOTE': 'conversation A note',
        'draft-2-REPLY': 'conversation B reply',
        'draft-2-NOTE': 'conversation B note',
      };
      const { wrapper, store } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
        inboxes: {
          1: { channel_type: 'Channel::WebWidget' },
          2: { channel_type: 'Channel::Instagram' },
        },
        drafts,
        isMetaMessageSendingDisabled: true,
      });
      await nextTick();

      store.commit('selectChat', { ...REPLIABLE, id: 2, inbox_id: 2 });
      await nextTick();

      expect(editor(wrapper)).toMatchObject({
        editorId: 'draft-2-NOTE',
        modelValue: 'conversation B note',
      });
      Object.entries(drafts).forEach(([key, message]) => {
        expect(store.getters['draftMessages/get'](key)).toBe(message);
      });
    });
  });

  describe.each(CHANNELS)('$name', ({ name, inbox }) => {
    // #1895: a janela de emojis própria do fork em todos os canais, no lugar da do Chatwoot.
    it('opens the fork emoji window and inserts the chosen emoji', async () => {
      const { wrapper } = mountWith({ inbox });
      expect(wrapper.findComponent(JanelaDeEmojis).exists()).toBe(false);

      bottomPanel(wrapper).toggleEmojiPicker();
      await nextTick();
      const janela = wrapper.findComponent(JanelaDeEmojis);
      expect(janela.exists()).toBe(true);
      expect(wrapper.findComponent({ name: 'EmojiIconPicker' }).exists()).toBe(
        false
      );

      janela.vm.$emit('escolher', '😀');
      await nextTick();
      expect(editor(wrapper).updateSelectionWith).toBe('😀');

      janela.vm.$emit('fechar');
      await nextTick();
      expect(wrapper.findComponent(JanelaDeEmojis).exists()).toBe(false);
    });

    it('locks the composer and hides template sends when a bot owns a pending conversation', () => {
      const { wrapper } = mountWith({
        inbox,
        chat: {
          status: 'pending',
          meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
        },
      });

      expect(topPanel(wrapper).isReplyRestricted).toBe(true);
      expect(bottomPanel(wrapper).enableWhatsAppTemplates).toBe(false);
      expect(bottomPanel(wrapper).enableContentTemplates).toBe(false);
      // The note composer stays usable — this is a restriction, not a lockout.
      expect(topPanel(wrapper).isEditorDisabled).toBe(false);
    });

    it('opens directly in note mode when a bot already owns the pending conversation', () => {
      const { wrapper, store } = mountWith({
        inbox,
        chat: {
          can_reply: false,
          status: 'pending',
          meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
        },
      });

      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(true);
      expect(store.getters['draftMessages/getReplyEditorMode']).toBe(
        REPLY_EDITOR_MODES.NOTE
      );
      expect(topPanel(wrapper).isEditorDisabled).toBe(false);
    });

    it('opens in reply mode for every other conversation', () => {
      const { wrapper, store } = mountWith({ inbox });

      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(false);
      expect(store.getters['draftMessages/getReplyEditorMode']).toBe(
        REPLY_EDITOR_MODES.REPLY
      );
    });

    it.each(['open', 'resolved', 'snoozed'])(
      'leaves the composer open when a bot owns a %s conversation',
      status => {
        const { wrapper } = mountWith({
          inbox,
          chat: {
            status,
            meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
          },
        });

        expect(topPanel(wrapper).isReplyRestricted).toBe(false);
        expect(bottomPanel(wrapper).enableWhatsAppTemplates).toBe(true);
      }
    );

    it('leaves the composer open when a human owns a pending conversation', () => {
      const { wrapper } = mountWith({
        inbox,
        chat: {
          status: 'pending',
          meta: { sender: { id: 2 }, assignee_type: 'User' },
        },
      });

      expect(topPanel(wrapper).isReplyRestricted).toBe(false);
      expect(bottomPanel(wrapper).enableWhatsAppTemplates).toBe(true);
    });

    it('matches the existing messaging-window rule when no bot is involved', () => {
      const { wrapper } = mountWith({
        inbox,
        chat: { can_reply: false, status: 'resolved' },
      });

      const stillRepliable = exemptFromMessagingWindow(name);
      expect(topPanel(wrapper).isReplyRestricted).toBe(!stillRepliable);
      expect(bottomPanel(wrapper).enableWhatsAppTemplates).toBe(stillRepliable);
      // WhatsApp/API disable the editor and steer to templates; everywhere
      // else the composer falls back to a usable private note.
      expect(topPanel(wrapper).isEditorDisabled).toBe(stillRepliable);
    });
  });

  it('hides the template action when the inbox has no templates synced', () => {
    const { wrapper } = mountWith({
      inbox: { channel_type: 'Channel::Whatsapp' },
      chat: { can_reply: false, status: 'open' },
      templates: [],
    });

    expect(bottomPanel(wrapper).enableWhatsAppTemplates).toBe(false);
    expect(topPanel(wrapper).isReplyRestricted).toBe(false);
  });

  describe('drafts', () => {
    const DRAFTS = {
      'draft-1-REPLY': 'half typed reply',
      'draft-1-NOTE': 'a note',
    };

    it('loads the note draft while a bot owns the conversation', async () => {
      const { wrapper } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
        chat: {
          status: 'pending',
          meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
        },
        drafts: DRAFTS,
      });
      await nextTick();

      expect(editor(wrapper)).toMatchObject({
        editorId: 'draft-1-NOTE',
        modelValue: 'a note',
      });
    });

    it('leaves the saved reply draft intact and restores it on takeover', async () => {
      const { wrapper, store } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
        chat: {
          status: 'pending',
          meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
        },
        drafts: DRAFTS,
      });
      await nextTick();
      expect(store.getters['draftMessages/get']('draft-1-REPLY')).toBe(
        'half typed reply'
      );

      store.commit('selectChat', {
        ...REPLIABLE,
        status: 'open',
        meta: { sender: { id: 2 }, assignee_type: 'User' },
      });
      await nextTick();

      expect(editor(wrapper)).toMatchObject({
        editorId: 'draft-1-REPLY',
        modelValue: 'half typed reply',
      });
    });
  });

  describe('#3508: Anotar o que foi combinado na ligação', () => {
    const anotar = async drafts => {
      const { wrapper, store } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
        chat: { can_reply: true, status: 'open' },
        drafts,
      });
      await nextTick();
      emitter.emit(ANOTAR_LIGACAO, 'Combinado na ligação das 14:02: ');
      await flushPromises();
      return { wrapper, store };
    };

    it('abre a nota privada já começada, e a resposta guardada fica', async () => {
      const { wrapper, store } = await anotar({
        'draft-1-REPLY': 'resposta pela metade',
      });

      expect(topPanel(wrapper).mode).toBe(REPLY_EDITOR_MODES.NOTE);
      expect(wrapper.vm.message).toBe('Combinado na ligação das 14:02: ');
      expect(store.getters['draftMessages/get']('draft-1-REPLY')).toBe(
        'resposta pela metade'
      );
    });

    it('o que já estava na nota fica, e o começo entra embaixo', async () => {
      const { wrapper } = await anotar({ 'draft-1-NOTE': 'ligar amanhã' });

      expect(wrapper.vm.message).toBe(
        'ligar amanhã\n\nCombinado na ligação das 14:02: '
      );
    });
  });

  describe('#3530: Escrever para o cliente, da ligação', () => {
    it('na nota privada, volta para "Responder" antes de pôr a mensagem pronta', async () => {
      const { wrapper } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
        chat: { can_reply: true, status: 'open' },
      });
      await nextTick();
      emitter.emit(ANOTAR_LIGACAO, 'Combinado: ');
      await flushPromises();
      expect(topPanel(wrapper).mode).toBe(REPLY_EDITOR_MODES.NOTE);

      const inserida = vi.fn();
      const aceito = vi.fn();
      emitter.on(BUS_EVENTS.INSERT_INTO_RICH_EDITOR, inserida);
      emitter.emit(ESCREVER_PARA_O_CLIENTE, {
        texto: 'Oi! Vi que você ligou.',
        aceito,
      });
      await flushPromises();
      emitter.off(BUS_EVENTS.INSERT_INTO_RICH_EDITOR, inserida);

      expect(topPanel(wrapper).mode).toBe(REPLY_EDITOR_MODES.REPLY);
      expect(inserida).toHaveBeenCalledWith('Oi! Vi que você ligou.');
      expect(aceito).toHaveBeenCalled();
    });

    it('com a resposta ao cliente travada, o texto não vai para a nota', async () => {
      const { wrapper } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
        chat: { can_reply: false, status: 'open' },
      });
      await nextTick();

      const inserida = vi.fn();
      const aceito = vi.fn();
      emitter.on(BUS_EVENTS.INSERT_INTO_RICH_EDITOR, inserida);
      emitter.emit(ESCREVER_PARA_O_CLIENTE, {
        texto: 'Oi! Vi que você ligou.',
        aceito,
      });
      await flushPromises();
      emitter.off(BUS_EVENTS.INSERT_INTO_RICH_EDITOR, inserida);

      expect(inserida).not.toHaveBeenCalled();
      // O cartão da ligação continua, com o botão, para tentar de novo depois de atribuir.
      expect(aceito).not.toHaveBeenCalled();
      expect(wrapper.vm.message).toBe('');
    });

    it('gravando um áudio, o texto não some: o áudio fica e o cartão também', async () => {
      const { wrapper } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
        chat: { can_reply: true, status: 'open' },
      });
      await nextTick();
      wrapper.vm.showAudioRecorder = true;
      wrapper.vm.isRecordingAudio = true;
      await nextTick();

      const inserida = vi.fn();
      const aceito = vi.fn();
      emitter.on(BUS_EVENTS.INSERT_INTO_RICH_EDITOR, inserida);
      emitter.emit(ESCREVER_PARA_O_CLIENTE, {
        texto: 'Oi! Vi que você ligou.',
        aceito,
      });
      await flushPromises();
      emitter.off(BUS_EVENTS.INSERT_INTO_RICH_EDITOR, inserida);

      expect(inserida).not.toHaveBeenCalled();
      expect(aceito).not.toHaveBeenCalled();
      expect(wrapper.vm.isRecordingAudio).toBe(true);
    });
  });

  it('offers content templates on Twilio WhatsApp when no bot owns the conversation', () => {
    const { wrapper } = mountWith({
      inbox: { channel_type: 'Channel::TwilioSms', medium: 'whatsapp' },
      chat: { can_reply: true, status: 'open' },
    });

    expect(bottomPanel(wrapper).enableContentTemplates).toBe(true);
  });

  describe('on selecting a conversation', () => {
    const selectChat = async chat => {
      const { wrapper, store } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
      });
      store.commit('selectChat', { ...REPLIABLE, id: 99, ...chat });
      await nextTick();
      return { wrapper, store };
    };

    it('switches to note mode when a bot owns a pending conversation', async () => {
      const { wrapper } = await selectChat({
        status: 'pending',
        meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
      });

      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(true);
    });

    it('stays in reply mode when a human owns a pending conversation', async () => {
      const { wrapper } = await selectChat({
        status: 'pending',
        meta: { sender: { id: 2 }, assignee_type: 'User' },
      });

      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(false);
    });

    it('closes an open template modal when a bot takes over the conversation', async () => {
      const { wrapper, store } = mountWith({
        inbox: { channel_type: 'Channel::Whatsapp' },
      });
      wrapper
        .findComponent({ name: 'ReplyBottomPanel' })
        .vm.$emit('selectWhatsappTemplate');
      await nextTick();
      expect(wrapper.findComponent(WhatsappTemplates).props('show')).toBe(true);

      store.commit('selectChat', {
        ...REPLIABLE,
        status: 'pending',
        meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
      });
      await nextTick();

      expect(wrapper.findComponent(WhatsappTemplates).props('show')).toBe(
        false
      );
    });

    it('returns to reply mode once the agent takes over', async () => {
      const { wrapper, store } = await selectChat({
        status: 'pending',
        meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
      });
      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(true);

      store.commit('selectChat', {
        ...REPLIABLE,
        id: 99,
        status: 'open',
        meta: { sender: { id: 2 }, assignee_type: 'User' },
      });
      await nextTick();

      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(false);
      expect(topPanel(wrapper).isReplyRestricted).toBe(false);
      expect(store.getters['draftMessages/getReplyEditorMode']).toBe(
        REPLY_EDITOR_MODES.REPLY
      );
    });

    it('keeps the agent in note mode after they chose it themselves', async () => {
      const { wrapper } = await selectChat({});
      wrapper
        .findComponent({ name: 'ReplyTopPanel' })
        .vm.$emit('setReplyMode', REPLY_EDITOR_MODES.NOTE);
      await nextTick();

      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(true);
    });

    it('mirrors the forced note mode into the draftMessages store', async () => {
      const { store } = await selectChat({
        status: 'pending',
        meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
      });

      expect(store.getters['draftMessages/getReplyEditorMode']).toBe(
        REPLY_EDITOR_MODES.NOTE
      );
    });
  });
});

describe('ReplyBox CRM subject', () => {
  it('sends the chosen subject with the message, and nothing without one', async () => {
    const { wrapper, store } = mountWith({
      inbox: { channel_type: 'Channel::Api' },
    });
    const dispatch = vi.spyOn(store, 'dispatch').mockResolvedValue();

    await wrapper.vm.sendMessage({ conversationId: 1, message: 'Oi' });
    expect(dispatch).toHaveBeenCalledWith('createPendingMessageAndSend', {
      conversationId: 1,
      message: 'Oi',
    });

    wrapper.vm.crmSubjectCardId = 5;
    await wrapper.vm.sendMessage({
      conversationId: 1,
      message: 'Segue a proposta',
      contentAttributes: { in_reply_to: 3 },
    });
    expect(dispatch).toHaveBeenCalledWith('createPendingMessageAndSend', {
      conversationId: 1,
      message: 'Segue a proposta',
      contentAttributes: { in_reply_to: 3, crm_card_id: 5 },
    });
  });

  describe('email quote flag', () => {
    const EMAIL_INBOX = {
      channel_type: 'Channel::Email',
      email: 'support@acme.inc',
    };
    const LAST_EMAIL = {
      id: 5,
      message_type: 0,
      content: 'Where is my order?',
      created_at: 1700000000,
      content_attributes: { email: { from: ['priya@example.com'] } },
    };
    // Fork: the quote follows the inbox's "include the thread" switch (UI setting), not upstream's remove button.
    const mountEmail = ({ quoted = true } = {}) =>
      mountWith({
        inbox: EMAIL_INBOX,
        chat: REPLIABLE,
        lastEmail: LAST_EMAIL,
        uiSettings: { channel_email_quoted_reply_enabled: quoted },
      });

    it('flags a reply that ends with the appended thread', () => {
      const { wrapper } = mountEmail();

      const payload = wrapper.vm.getMessagePayload('It ships today.');

      expect(payload.message).toContain('> Where is my order?');
      expect(payload.contentAttributes).toEqual({ email_quote_appended: true });
      wrapper.unmount();
    });

    it('marks the reply as unquoted when the agent removed the thread', () => {
      const { wrapper } = mountEmail({ quoted: false });

      const payload = wrapper.vm.getMessagePayload('It ships today.');

      expect(payload.message).toBe('It ships today.');
      expect(payload.contentAttributes).toEqual({
        email_quote_appended: false,
      });
      wrapper.unmount();
    });

    it('sends no flag on a private note', async () => {
      const { wrapper } = mountEmail();
      wrapper
        .findComponent({ name: 'ReplyTopPanel' })
        .vm.$emit('setReplyMode', REPLY_EDITOR_MODES.NOTE);
      await nextTick();

      const payload = wrapper.vm.getMessagePayload('Internal note');

      expect(payload.contentAttributes).toBeUndefined();
      wrapper.unmount();
    });
  });
});

// #2249: o repasse do assunto recebe só a pessoa responsável; robô com o meu id não conta.
describe('ReplyBox CRM subject: responsável do repasse (#2249)', () => {
  const globalConfigAntes = window.globalConfig;
  beforeEach(() => {
    window.globalConfig = { CRM_KANBAN_ENABLED: 'true' };
  });
  afterEach(() => {
    window.globalConfig = globalConfigAntes;
  });

  it.each([
    ['AgentBot', null],
    ['Captain::Assistant', null],
    ['User', 7],
  ])(
    'responsável %s com o id do usuário: assignee-id %s',
    (assigneeType, esperado) => {
      const { wrapper } = mountWith({
        inbox: { channel_type: 'Channel::Api' },
        chat: {
          meta: {
            sender: { id: 2 },
            assignee: { id: 7 },
            assignee_type: assigneeType,
          },
        },
      });
      const repasse = wrapper.findComponent({ name: 'CrmRepasseDoAssunto' });
      expect(repasse.exists()).toBe(true);
      expect(repasse.props('assigneeId')).toBe(esperado);
    }
  );
});

// #2067: o ícone "ficar com a conversa ao enviar" ao lado do Enviar; quem atribui é o servidor.
describe('ReplyBox ficar com a conversa (#2067)', () => {
  const FLAG = 'ficar_com_a_conversa_ao_enviar';
  const ANA = { id: 9, name: 'Ana' };
  const LIA = { id: 3, name: 'Lia' };
  const montar = (meta, { inbox, ligada = true } = {}) =>
    mountWith({
      inbox: inbox || {
        channel_type: 'Channel::Whatsapp',
        provider: 'whatsapp_cloud',
      },
      chat: { meta: { sender: { id: 2 }, ...meta } },
      features: ligada ? [FLAG] : [],
    });
  const envios = dispatch =>
    dispatch.mock.calls
      .filter(([nome]) => nome === 'createPendingMessageAndSend')
      .map(([, payload]) => payload);
  const enviado = dispatch => envios(dispatch)[0];
  // Espia o envio sem engolir o rascunho (onde a escolha do ícone fica guardada).
  const espiar = (store, responder = () => Promise.resolve({})) => {
    const original = store.dispatch.bind(store);
    return vi
      .spyOn(store, 'dispatch')
      .mockImplementation((nome, payload) =>
        nome.startsWith('draftMessages/')
          ? original(nome, payload)
          : responder(nome, payload)
      );
  };
  const esperar = async () => {
    await nextTick();
    await new Promise(resolve => {
      setTimeout(resolve, 0);
    });
  };

  it.each([
    ['sem ninguém', {}, true],
    ['com a IA', { assignee: LIA, assignee_type: 'AgentBot' }, true],
    ['com colega', { assignee: ANA, assignee_type: 'User' }, false],
  ])('%s: o ícone aparece mesmo sem nada digitado', (_n, meta, ligada) => {
    const { wrapper } = montar(meta);
    expect(bottomPanel(wrapper).ficar).toMatchObject({ aplica: true, ligada });
  });

  it('não aparece quando a conversa já é minha', () => {
    const { wrapper } = montar({ assignee: { id: 7 }, assignee_type: 'User' });
    expect(bottomPanel(wrapper).ficar).toBeNull();
  });

  // Pega a tela nova com a flag desligada: fica exatamente como na main.
  it('flag desligada: sem ícone, com a faixa "Atribuir a mim" e nada a mais no envio', async () => {
    const { wrapper, store } = montar(
      { assignee: LIA, assignee_type: 'AgentBot' },
      { ligada: false }
    );
    expect(bottomPanel(wrapper).ficar).toBeNull();
    expect(
      wrapper.findComponent({ name: 'ReplyBoxBanner' }).props('ficarAoEnviar')
    ).toBe(false);

    const dispatch = espiar(store);
    await wrapper.vm.sendMessage({ conversationId: 1, message: 'Oi' });
    expect(enviado(dispatch)).toEqual({ conversationId: 1, message: 'Oi' });
  });

  it('flag ligada: a faixa "Atribuir a mim" sai', () => {
    const { wrapper } = montar({});
    expect(
      wrapper.findComponent({ name: 'ReplyBoxBanner' }).props('ficarAoEnviar')
    ).toBe(true);
  });

  it('nunca na nota privada, e a nota não pede para ficar', async () => {
    const { wrapper, store } = montar({});
    wrapper.vm.setReplyMode(REPLY_EDITOR_MODES.NOTE);
    await nextTick();
    expect(bottomPanel(wrapper).ficar).toBeNull();

    const dispatch = espiar(store);
    await wrapper.vm.sendMessage({
      conversationId: 1,
      message: 'nota',
      private: true,
    });
    expect(enviado(dispatch).ficarComAConversa).toBe(false);
  });

  it('o envio leva o dono que a tela viu', async () => {
    const { wrapper, store } = montar({ assignee: ANA, assignee_type: 'User' });
    const dispatch = espiar(store);

    await wrapper.vm.sendMessage({ conversationId: 1, message: 'Oi' });
    expect(enviado(dispatch)).toMatchObject({
      ficarComAConversa: false,
      ficarComAConversaDe: { tipo: 'pessoa', id: 9 },
    });
  });

  it('o modelo segue a regra do texto: de colega continua com o colega', async () => {
    const { wrapper, store } = montar({ assignee: ANA, assignee_type: 'User' });
    const dispatch = espiar(store);

    await wrapper.vm.onSendWhatsAppReply({
      message: 'Olá',
      templateParams: { name: 'oi' },
    });
    expect(enviado(dispatch)).toMatchObject({
      templateParams: { name: 'oi' },
      ficarComAConversa: false,
    });
  });

  it('ligar o ícone vale para aquela mensagem e volta ao padrão depois de enviar', async () => {
    const { wrapper, store } = montar({ assignee: ANA, assignee_type: 'User' });
    const dispatch = espiar(store);

    wrapper.vm.ficar.alternar();
    await wrapper.vm.onSendWhatsAppReply({
      message: 'Olá',
      templateParams: { name: 'oi' },
    });
    expect(enviado(dispatch).ficarComAConversa).toBe(true);
    expect(wrapper.vm.ficar.ligada).toBe(false);
  });

  it('texto e anexo que saem em várias mensagens levam a mesma decisão', () => {
    const { wrapper, store } = montar({
      assignee: LIA,
      assignee_type: 'AgentBot',
    });
    const dispatch = espiar(store);
    wrapper.vm.message = 'Segue a foto';
    wrapper.vm.attachedFiles = [
      { resource: { file: new Blob(['x']) }, isPrivate: false },
    ];

    wrapper.vm.confirmOnSendReply();

    // Uma com a foto e o texto como legenda (Cloud API: um anexo por mensagem).
    expect(envios(dispatch)).toHaveLength(1);
    envios(dispatch).forEach(payload => {
      expect(payload).toMatchObject({
        ficarComAConversa: true,
        ficarComAConversaDe: { tipo: 'ia' },
      });
    });
  });

  // Pega a conversa que ninguém pega quando a 1ª parte falha e a 2ª sai (as partes saem em paralelo).
  it('dois anexos: duas mensagens, todas com o mesmo pedido', () => {
    const { wrapper, store } = montar({ assignee: ANA, assignee_type: 'User' });
    const dispatch = espiar(store);
    wrapper.vm.ficar.alternar();
    wrapper.vm.message = 'Seguem as duas';
    wrapper.vm.attachedFiles = [
      { resource: { file: new Blob(['a']) }, isPrivate: false },
      { resource: { file: new Blob(['b']) }, isPrivate: false },
    ];

    wrapper.vm.confirmOnSendReply();

    expect(envios(dispatch)).toHaveLength(2);
    expect(envios(dispatch).map(p => p.ficarComAConversa)).toEqual([
      true,
      true,
    ]);
  });

  // Pega o envio que passou a esperar o servidor para rolar, avisar, limpar o rascunho e medir
  // (vale para todas as contas, inclusive com a flag desligada).
  describe('ordem do envio igual à main', () => {
    const ouvir = async () => {
      const ouvidos = [];
      const enviados = () => ouvidos.push('MESSAGE_SENT');
      const toasts = () => ouvidos.push('toast');
      emitter.on(BUS_EVENTS.MESSAGE_SENT, enviados);
      emitter.on('newToastMessage', toasts);
      return {
        ouvidos,
        parar: () => {
          emitter.off(BUS_EVENTS.MESSAGE_SENT, enviados);
          emitter.off('newToastMessage', toasts);
        },
      };
    };
    const servidorParado = () => {
      const servidor = {};
      servidor.promessa = new Promise((resolve, reject) => {
        Object.assign(servidor, { resolve, reject });
      });
      return servidor;
    };

    it.each([
      ['desligada', false],
      ['ligada', true],
    ])(
      'flag %s: avisa e apaga o rascunho antes da resposta do servidor',
      async (_n, ligada) => {
        const { wrapper, store } = montar({}, { ligada });
        const servidor = servidorParado();
        const dispatch = espiar(store, nome =>
          nome === 'createPendingMessageAndSend'
            ? servidor.promessa
            : Promise.resolve({})
        );
        const escuta = await ouvir();

        const envio = wrapper.vm.sendMessage({
          conversationId: 1,
          message: 'Oi',
        });
        expect(escuta.ouvidos).toEqual(['MESSAGE_SENT']);
        const nomes = dispatch.mock.calls.map(([nome]) => nome);
        expect(nomes.indexOf('draftMessages/delete')).toBeGreaterThan(
          nomes.indexOf('createPendingMessageAndSend')
        );
        expect(dispatch).toHaveBeenCalledWith('draftMessages/delete', {
          key: 'draft-1-REPLY',
        });

        servidor.resolve({});
        await envio;
        escuta.parar();
      }
    );

    it('flag desligada: a recusa do servidor não vira aviso (como na main)', async () => {
      const { wrapper, store } = montar({}, { ligada: false });
      espiar(store, nome =>
        nome === 'createPendingMessageAndSend'
          ? Promise.reject(new Error('x'))
          : Promise.resolve({})
      );
      const escuta = await ouvir();

      const resultado = await wrapper.vm.sendMessage({
        conversationId: 1,
        message: 'Oi',
      });
      await esperar();
      escuta.parar();

      expect(resultado).toEqual({ ok: false });
      expect(escuta.ouvidos).toEqual(['MESSAGE_SENT']);
    });

    it('flag ligada: a recusa do servidor avisa', async () => {
      const { wrapper, store } = montar({});
      espiar(store, nome =>
        nome === 'createPendingMessageAndSend'
          ? Promise.reject(new Error('x'))
          : Promise.resolve({})
      );
      const escuta = await ouvir();

      await wrapper.vm.sendMessage({ conversationId: 1, message: 'Oi' });
      await esperar();
      escuta.parar();

      expect(escuta.ouvidos).toEqual(['MESSAGE_SENT', 'toast']);
    });

    // Pega o rascunho de outra conversa apagado quando a resposta chega depois da troca.
    it('trocar de conversa durante um envio lento não apaga o rascunho da outra', async () => {
      const { wrapper, store } = montar({});
      const servidor = servidorParado();
      const dispatch = espiar(store, nome =>
        nome === 'createPendingMessageAndSend'
          ? servidor.promessa
          : Promise.resolve({})
      );

      const envio = wrapper.vm.sendMessage({
        conversationId: 1,
        message: 'Oi',
      });
      store.commit('selectChat', { ...REPLIABLE, id: 2 });
      store.commit('setDraft', {
        key: 'draft-2-REPLY',
        message: 'rascunho da 2',
      });
      await nextTick();
      servidor.resolve({});
      await envio;
      await esperar();

      const apagados = dispatch.mock.calls
        .filter(([nome]) => nome === 'draftMessages/delete')
        .map(([, { key }]) => key);
      expect(apagados).not.toContain('draft-2-REPLY');
      expect(store.state.drafts['draft-2-REPLY']).toBe('rascunho da 2');
    });
  });

  // Pega a escolha perdida quando o envio falha (a promessa do envio não voltava).
  it('o envio falhou: a escolha do ícone volta', async () => {
    const { wrapper, store } = montar({ assignee: ANA, assignee_type: 'User' });
    espiar(store, nome =>
      nome === 'createPendingMessageAndSend'
        ? Promise.reject(new Error('x'))
        : Promise.resolve({})
    );
    wrapper.vm.ficar.alternar();

    await wrapper.vm.sendMessage({ conversationId: 1, message: 'Oi' });
    await esperar();

    expect(wrapper.vm.ficar.ligada).toBe(true);
  });

  // Pega o aviso falso: uma parte ficou, a outra achou a conversa já minha ou perdeu a trava.
  it.each([
    ['nenhuma parte ficou: avisa', [true, true], true],
    ['uma parte ficou: não avisa', [true, false], false],
  ])('em partes, %s', async (_n, naoDeu, avisa) => {
    const { wrapper, store } = montar({});
    const alertas = [];
    const escutar = mensagem => alertas.push(mensagem);
    emitter.on('newToastMessage', escutar);
    const respostas = naoDeu.map(nao =>
      nao ? { ficar_com_a_conversa_nao_deu: true } : {}
    );
    espiar(store, nome =>
      Promise.resolve(
        nome === 'createPendingMessageAndSend' ? respostas.shift() : {}
      )
    );
    wrapper.vm.message = 'Seguem';
    wrapper.vm.attachedFiles = [
      { resource: { file: new Blob(['a']) }, isPrivate: false },
      { resource: { file: new Blob(['b']) }, isPrivate: false },
    ];

    wrapper.vm.confirmOnSendReply();
    await esperar();
    emitter.off('newToastMessage', escutar);

    expect(
      JSON.stringify(alertas).includes('CONVERSA_CANAL.FICAR.NAO_DEU')
    ).toBe(avisa);
  });

  it('o servidor não conseguiu ficar com a conversa: a tela avisa', async () => {
    const { wrapper, store } = montar({});
    const alertas = [];
    const escutar = mensagem => alertas.push(mensagem);
    emitter.on('newToastMessage', escutar);
    espiar(store, () =>
      Promise.resolve({ ficar_com_a_conversa_nao_deu: true })
    );

    await wrapper.vm.sendMessage({ conversationId: 1, message: 'Oi' });
    await esperar();
    emitter.off('newToastMessage', escutar);

    expect(JSON.stringify(alertas)).toContain('CONVERSA_CANAL.FICAR.NAO_DEU');
  });

  it('ficou: relê a conversa uma vez por envio, não por parte', async () => {
    const { wrapper, store } = montar({});
    const dispatch = espiar(store);
    wrapper.vm.message = 'Segue';
    wrapper.vm.attachedFiles = [
      { resource: { file: new Blob(['a']) }, isPrivate: false },
      { resource: { file: new Blob(['b']) }, isPrivate: false },
    ];

    wrapper.vm.confirmOnSendReply();
    await esperar();

    const releituras = dispatch.mock.calls.filter(
      ([nome]) => nome === 'getConversation'
    );
    expect(releituras).toEqual([['getConversation', 1]]);
  });

  it('o evento ao vivo já trouxe o dono novo: não relê', async () => {
    const { wrapper, store } = montar({});
    const dispatch = espiar(store, nome => {
      if (nome === 'createPendingMessageAndSend') {
        store.commit('selectChat', {
          ...store.state.chat,
          meta: {
            sender: { id: 2 },
            assignee: { id: 7 },
            assignee_type: 'User',
          },
        });
      }
      return Promise.resolve({});
    });

    await wrapper.vm.sendMessage({ conversationId: 1, message: 'Oi' });
    await esperar();

    expect(dispatch).not.toHaveBeenCalledWith('getConversation', 1);
  });

  describe('o "+" (onSendRichMessage)', () => {
    const RICO = { content: 'Escolha', richMessage: { type: 'options' } };
    const pendente = dispatch =>
      dispatch.mock.calls.find(([nome]) => nome === 'sendMessageWithData')[1];

    it('leva a mesma regra do texto', async () => {
      const { wrapper, store } = montar({
        assignee: LIA,
        assignee_type: 'AgentBot',
      });
      const dispatch = espiar(store);

      await wrapper.vm.onSendRichMessage(RICO);

      expect(pendente(dispatch)).toMatchObject({
        ficarComAConversa: true,
        ficarComAConversaDe: { tipo: 'ia' },
      });
    });

    it('recusado: a escolha volta e o erro sobe para a janela', async () => {
      const { wrapper, store } = montar({
        assignee: ANA,
        assignee_type: 'User',
      });
      espiar(store, nome =>
        nome === 'sendMessageWithData'
          ? Promise.reject(new Error('recusada'))
          : Promise.resolve({})
      );
      wrapper.vm.ficar.alternar();

      await expect(wrapper.vm.onSendRichMessage(RICO)).rejects.toThrow(
        'recusada'
      );
      expect(wrapper.vm.ficar.ligada).toBe(true);
    });
  });
});

describe('ReplyBox #1702 (conversa com a cara do WhatsApp)', () => {
  const RICO = {
    content: 'Escolha',
    richMessage: { type: 'options', options: [] },
  };

  it('o "+" envia esperando o servidor, com o assunto do CRM e a resposta citada', async () => {
    const { wrapper, store } = mountWith({
      inbox: { channel_type: 'Channel::Whatsapp' },
    });
    const dispatch = vi.spyOn(store, 'dispatch').mockResolvedValue();
    wrapper.vm.crmSubjectCardId = 5;
    wrapper.vm.inReplyTo = { id: 3 };

    await wrapper.vm.onSendRichMessage(RICO);

    const [acao, pendente] = dispatch.mock.calls.find(
      ([nome]) => nome === 'sendMessageWithData'
    );
    expect(acao).toBe('sendMessageWithData');
    expect(pendente).toMatchObject({
      conversation_id: 1,
      content: 'Escolha',
      private: false,
      contentAttributes: {
        rich_message: RICO.richMessage,
        in_reply_to: 3,
        crm_card_id: 5,
      },
    });
  });

  it('o "+" devolve a recusa do servidor para a janela mostrar', async () => {
    const { wrapper, store } = mountWith({
      inbox: { channel_type: 'Channel::Whatsapp' },
    });
    const recusa = { response: { data: { error: 'Título repetido.' } } };
    vi.spyOn(store, 'dispatch').mockImplementation(nome =>
      nome === 'sendMessageWithData'
        ? Promise.reject(recusa)
        : Promise.resolve()
    );

    await expect(wrapper.vm.onSendRichMessage(RICO)).rejects.toBe(recusa);
  });

  it('com a chave desligada, a caixa fica como sempre', () => {
    const { wrapper } = mountWith({
      inbox: { channel_type: 'Channel::Whatsapp' },
    });
    expect(wrapper.vm.textoDoCampo).toBe('');
    expect(wrapper.vm.messagePlaceHolder).toBe('CONVERSATION.FOOTER.MSG_INPUT');
    expect(wrapper.findComponent({ name: 'GravadorDoWhatsapp' }).exists()).toBe(
      false
    );
  });
});

describe('ReplyBox #1702: Documento do "+" marca o anexo, não o envio', () => {
  const anexo = (nome, comoDocumento) => ({
    resource: { file: new File(['x'], nome) },
    comoDocumento,
  });

  it('num envio só (WAHA), diz quais anexos vão como documento', () => {
    const { wrapper } = mountWith({ inbox: { channel_type: 'Channel::Api' } });
    wrapper.vm.attachedFiles = [
      anexo('foto.jpg', false),
      anexo('foto-original.jpg', true),
    ];
    const payload = wrapper.vm.getMessagePayload('Oi');
    expect(payload.files).toHaveLength(2);
    expect(payload.documentIndexes).toEqual([1]);
  });

  it('sem documento, o envio fica como sempre', () => {
    const { wrapper } = mountWith({ inbox: { channel_type: 'Channel::Api' } });
    wrapper.vm.attachedFiles = [anexo('foto.jpg', false)];
    expect(wrapper.vm.getMessagePayload('Oi')).not.toHaveProperty(
      'documentIndexes'
    );
  });

  it('um envio por anexo (WhatsApp oficial): cada um leva a sua marca', () => {
    const { wrapper } = mountWith({
      inbox: { channel_type: 'Channel::Whatsapp' },
    });
    wrapper.vm.attachedFiles = [
      anexo('foto.jpg', false),
      anexo('foto-original.jpg', true),
    ];
    const payloads = wrapper.vm.getMultipleMessagesPayload('Oi');
    expect(payloads.map(p => p.documentIndexes)).toEqual([[], [0]]);
  });
});

describe('ReplyBox #2113: respondendo a uma mensagem do Instagram', () => {
  afterEach(() => {
    conversaDoInstagram.ligada = false;
  });

  const citacao = wrapper => wrapper.findComponent({ name: 'ReplyToMessage' });

  it('com a cara do Direct, a citação fica numa linha própria no topo da pílula', async () => {
    conversaDoInstagram.ligada = true;
    const { wrapper } = mountWith({
      inbox: { channel_type: 'Channel::Instagram' },
    });
    wrapper.vm.inReplyTo = { id: 3, content: 'Tem a bolsa em preto?' };
    await nextTick();

    expect(citacao(wrapper).exists()).toBe(true);
    expect(citacao(wrapper).attributes('data-resposta-do-instagram')).toBe('');
    expect(citacao(wrapper).element.parentElement.classList).toContain(
      'reply-box'
    );
  });

  it('sem a cara do Direct, a citação segue dentro do campo, como antes', async () => {
    const { wrapper } = mountWith({
      inbox: { channel_type: 'Channel::Instagram' },
    });
    wrapper.vm.inReplyTo = { id: 3, content: 'Tem a bolsa em preto?' };
    await nextTick();

    expect(citacao(wrapper).exists()).toBe(true);
    expect(
      citacao(wrapper).attributes('data-resposta-do-instagram')
    ).toBeUndefined();
    expect(citacao(wrapper).element.parentElement.classList).toContain(
      'reply-box__top'
    );
  });
});

describe('ReplyBox #3328: anexos', () => {
  const arquivo = (nome, tipo) => new File([nome], nome, { type: tipo });
  const ANEXOS = [
    arquivo('image.png', 'image/png'),
    arquivo('foto.jpg', 'image/jpeg'),
    arquivo('figurinha.webp', 'image/webp'),
    arquivo('contrato.pdf', 'application/pdf'),
  ];
  const AUDIO = arquivo('audio.ogg', 'audio/ogg');
  const embrulhar = file => ({
    name: file.name,
    type: file.type,
    size: file.size,
    file,
  });
  const esperarAnexos = (wrapper, quantos) =>
    vi.waitFor(() => expect(wrapper.vm.attachedFiles).toHaveLength(quantos), {
      timeout: 4000,
    });
  const anexar = async (wrapper, file, extras = {}) => {
    const antes = wrapper.vm.attachedFiles.length;
    wrapper.vm.onFileUpload({ ...embrulhar(file), ...extras });
    await esperarAnexos(wrapper, antes + 1);
  };
  const anexarTodos = async wrapper => {
    await anexar(wrapper, ANEXOS[0]);
    await anexar(wrapper, ANEXOS[1]);
    await anexar(wrapper, ANEXOS[2]);
    await anexar(wrapper, ANEXOS[3]);
    await anexar(wrapper, AUDIO, { isVoiceMessage: true });
  };
  const enviados = dispatch =>
    dispatch.mock.calls
      .filter(([acao]) => acao === 'createPendingMessageAndSend')
      .map(([, payload]) => payload);

  beforeEach(() => {
    subidas.length = 0;
  });

  describe('sem marca, sai o mesmo arquivo, na mesma ordem', () => {
    it.each(CHANNELS)('$name: resposta', async ({ inbox }) => {
      const { wrapper, store } = mountWith({ inbox });
      const dispatch = vi.spyOn(store, 'dispatch').mockResolvedValue();
      await anexarTodos(wrapper);

      wrapper.vm.confirmOnSendReply();

      const arquivos = enviados(dispatch).flatMap(({ files }) => files || []);
      [...ANEXOS, AUDIO].forEach((file, indice) =>
        expect(arquivos[indice]).toBe(file)
      );
      expect(arquivos).toHaveLength(5);
      expect(wrapper.vm.attachedFiles).toHaveLength(0);
    });

    it.each(CHANNELS)('$name: nota privada', async ({ inbox }) => {
      const { wrapper, store } = mountWith({ inbox });
      const dispatch = vi.spyOn(store, 'dispatch').mockResolvedValue();
      wrapper.vm.setReplyMode(REPLY_EDITOR_MODES.NOTE);
      await anexarTodos(wrapper);

      wrapper.vm.confirmOnSendReply();

      const [nota] = enviados(dispatch);
      expect(nota.private).toBe(true);
      expect(nota.files).toHaveLength(5);
      [...ANEXOS, AUDIO].forEach((file, indice) =>
        expect(nota.files[indice]).toBe(file)
      );
    });

    it('envio direto: vai o código de cada arquivo que subiu', async () => {
      const { wrapper } = mountWith({
        inbox: { channel_type: 'Channel::Api' },
        globalConfig: { directUploadsEnabled: true },
      });
      ANEXOS.forEach(file => wrapper.vm.onFileUpload(embrulhar(file)));
      expect(subidas.map(({ file }) => file)).toEqual(ANEXOS);
      subidas[0].terminou(null, { signed_id: 's0' });
      await esperarAnexos(wrapper, 1);
      subidas[1].terminou(null, { signed_id: 's1' });
      await esperarAnexos(wrapper, 2);
      expect(wrapper.vm.getMessagePayload('').files).toEqual(['s0', 's1']);
    });

    it('imagem colada vira anexo com o próprio arquivo', async () => {
      const { wrapper } = mountWith({
        inbox: { channel_type: 'Channel::Api' },
      });
      const colar = new Event('paste', { bubbles: true });
      colar.clipboardData = { files: [ANEXOS[0]] };
      document.dispatchEvent(colar);
      await esperarAnexos(wrapper, 1);
      expect(wrapper.vm.attachedFiles[0].resource.file).toBe(ANEXOS[0]);
      wrapper.unmount();
    });
  });

  describe('marcar a imagem', () => {
    const MARCADA = arquivo('image.png', 'image/png');
    const nomes = wrapper =>
      wrapper.vm.attachedFiles.map(
        ({ resource }) => resource.name || resource.signed_id
      );

    it.each(CHANNELS)(
      '$name: a marcada sai no lugar da original, na resposta e na nota',
      async ({ inbox }) => {
        const { wrapper, store } = mountWith({ inbox });
        const dispatch = vi.spyOn(store, 'dispatch').mockResolvedValue();
        const marcarEEnviar = async () => {
          await anexar(wrapper, ANEXOS[3]);
          await anexar(wrapper, ANEXOS[0]);
          await anexar(wrapper, ANEXOS[1]);
          await wrapper.vm.trocarPelaMarcada(
            wrapper.vm.attachedFiles[1],
            MARCADA
          );
          dispatch.mockClear();
          wrapper.vm.confirmOnSendReply();
          return enviados(dispatch).flatMap(({ files }) => files || []);
        };
        const conferir = arquivos => {
          expect(arquivos).toHaveLength(3);
          expect(arquivos[0]).toBe(ANEXOS[3]);
          expect(arquivos[1]).toBe(MARCADA);
          expect(arquivos[2]).toBe(ANEXOS[1]);
        };
        conferir(await marcarEEnviar());
        wrapper.vm.setReplyMode(REPLY_EDITOR_MODES.NOTE);
        conferir(await marcarEEnviar());
      }
    );

    it('imagem enviada como documento continua documento', async () => {
      const { wrapper } = mountWith({
        inbox: { channel_type: 'Channel::Whatsapp' },
      });
      await anexar(wrapper, ANEXOS[0], { comoDocumento: true });
      await wrapper.vm.trocarPelaMarcada(wrapper.vm.attachedFiles[0], MARCADA);
      expect(wrapper.vm.attachedFiles[0].comoDocumento).toBe(true);
    });

    describe('com o envio direto', () => {
      const comDuas = async () => {
        const { wrapper } = mountWith({
          inbox: { channel_type: 'Channel::Api' },
          globalConfig: { directUploadsEnabled: true },
        });
        wrapper.vm.onFileUpload(embrulhar(ANEXOS[0]));
        subidas[0].terminou(null, { signed_id: 's0' });
        await esperarAnexos(wrapper, 1);
        wrapper.vm.onFileUpload(embrulhar(ANEXOS[1]));
        subidas[1].terminou(null, { signed_id: 's1' });
        await esperarAnexos(wrapper, 2);
        return wrapper;
      };

      it('troca só depois que a marcada subiu', async () => {
        const wrapper = await comDuas();
        const troca = wrapper.vm.trocarPelaMarcada(
          wrapper.vm.attachedFiles[0],
          MARCADA
        );
        expect(subidas[2].file).toBe(MARCADA);
        expect(nomes(wrapper)).toEqual(['s0', 's1']);
        subidas[2].terminou(null, { signed_id: 's2' });
        await troca;
        expect(wrapper.vm.getMessagePayload('').files).toEqual(['s2', 's1']);
      });

      it('só a subida da marcada avisa que está andando', async () => {
        const wrapper = await comDuas();
        wrapper.vm.trocarPelaMarcada(wrapper.vm.attachedFiles[0], MARCADA);
        const ouvintes = subidas.map(({ aviso }) => {
          const upload = { addEventListener: vi.fn() };
          aviso.directUploadWillStoreFileWithXHR({ upload });
          return upload.addEventListener;
        });
        expect(ouvintes[0]).not.toHaveBeenCalled();
        expect(ouvintes[2]).toHaveBeenCalledWith(
          'progress',
          expect.any(Function)
        );
      });

      it('se a subida falha, a original continua e a janela fica sabendo', async () => {
        const wrapper = await comDuas();
        const troca = wrapper.vm.trocarPelaMarcada(
          wrapper.vm.attachedFiles[0],
          MARCADA
        );
        subidas[2].terminou('sem rede');
        await expect(troca).rejects.toBeUndefined();
        expect(nomes(wrapper)).toEqual(['s0', 's1']);
      });
    });

    it('em conversa que não aceita arquivo, a janela fica sabendo', async () => {
      const { wrapper } = mountWith({
        inbox: { channel_type: 'Channel::TwitterProfile' },
      });
      await expect(
        wrapper.vm.trocarPelaMarcada({ comoDocumento: false }, MARCADA)
      ).rejects.toBeUndefined();
    });

    it('acima do limite da caixa, diz o limite e mantém a original', async () => {
      const { wrapper } = mountWith({
        inbox: { channel_type: 'Channel::Api' },
      });
      await anexar(wrapper, ANEXOS[0]);
      const enorme = arquivo('image.png', 'image/png');
      Object.defineProperty(enorme, 'size', { value: 900 * 1024 * 1024 });
      await expect(
        wrapper.vm.trocarPelaMarcada(wrapper.vm.attachedFiles[0], enorme)
      ).rejects.toEqual({ limite: expect.any(Number) });
      expect(wrapper.vm.attachedFiles[0].resource.file).toBe(ANEXOS[0]);
    });

    it('com a janela aberta, nada é enviado; fechada, volta a enviar', async () => {
      const { wrapper, store } = mountWith({
        inbox: { channel_type: 'Channel::Api' },
      });
      const dispatch = vi.spyOn(store, 'dispatch').mockResolvedValue();
      await anexar(wrapper, ANEXOS[0]);
      const previa = wrapper.findComponent(AttachmentsPreview);
      await previa.props('trocarPelaMarcada')(
        wrapper.vm.attachedFiles[0],
        MARCADA
      );
      expect(wrapper.vm.attachedFiles[0].resource.file).toBe(MARCADA);
      previa.vm.$emit('marcando', true);
      await nextTick();
      expect(wrapper.vm.isReplyButtonDisabled).toBe(true);
      await wrapper.vm.onSendReply();
      expect(enviados(dispatch)).toHaveLength(0);
      previa.vm.$emit('marcando', false);
      await nextTick();
      await wrapper.vm.onSendReply();
      expect(enviados(dispatch)).toHaveLength(1);
    });
  });
});

describe('ReplyBox #3356: o arquivo fica na conversa em que foi escolhido', () => {
  const leituras = [];
  beforeEach(() => {
    subidas.length = 0;
    leituras.length = 0;
    const ler = FileReader.prototype.readAsDataURL;
    vi.spyOn(FileReader.prototype, 'readAsDataURL').mockImplementation(
      function lerEAvisar(file) {
        leituras.push(
          new Promise(resolve => {
            this.addEventListener('loadend', resolve);
          })
        );
        ler.call(this, file);
      }
    );
  });
  afterEach(() => vi.restoreAllMocks());
  const leuTudo = async () => {
    await Promise.all(leituras);
    await flushPromises();
  };

  const arquivo = (nome, tipo = 'application/pdf') =>
    new File([nome], nome, { type: tipo });
  const DE_A = arquivo('de-a.pdf');
  const DE_B = arquivo('de-b.pdf');
  const VOZ = arquivo('voz.ogg', 'audio/ogg');
  const embrulhar = file => ({
    name: file.name,
    type: file.type,
    size: file.size,
    file,
  });
  const montar = (directUploadsEnabled, inbox = 'Channel::Api') =>
    mountWith({
      inbox: { channel_type: inbox },
      globalConfig: { directUploadsEnabled },
    });
  const abrir = async (store, id) => {
    store.commit('selectChat', { ...REPLIABLE, id });
    await nextTick();
  };
  const subiu = file =>
    subidas
      .filter(subida => subida.file === file)
      .forEach(({ terminou }) => terminou(null, { signed_id: file.name }));
  const anexados = wrapper =>
    wrapper.vm.attachedFiles.map(
      ({ resource }) => resource.signed_id || resource.name
    );

  // Como cada caminho entrega o arquivo à caixa de resposta.
  const CAMINHOS = [
    {
      caminho: 'botão de anexo e arrastar',
      file: DE_A,
      escolher: wrapper => bottomPanel(wrapper).onFileUpload(embrulhar(DE_A)),
    },
    {
      caminho: 'colar',
      file: DE_A,
      escolher: () => {
        const colar = new Event('paste', { bubbles: true });
        colar.clipboardData = { files: [DE_A] };
        document.dispatchEvent(colar);
      },
    },
    {
      caminho: 'áudio gravado',
      file: VOZ,
      escolher: wrapper => wrapper.vm.onFinishRecorder(embrulhar(VOZ)),
    },
  ];

  describe.each([
    { modo: 'com envio direto', direto: true },
    { modo: 'sem envio direto', direto: false },
  ])('$modo', ({ direto }) => {
    it.each(CAMINHOS)(
      '$caminho: troca de conversa antes de terminar, e nada entra na nova',
      async ({ file, escolher }) => {
        const { wrapper, store } = montar(direto);
        escolher(wrapper);

        await abrir(store, 2);
        subiu(file);
        await leuTudo();
        expect(anexados(wrapper)).toEqual([]);

        // A conversa nova continua aceitando os arquivos dela.
        wrapper.vm.onFileUpload(embrulhar(DE_B));
        subiu(DE_B);
        await leuTudo();
        expect(anexados(wrapper)).toEqual(['de-b.pdf']);
      }
    );

    it.each(CAMINHOS)(
      '$caminho: sem trocar de conversa, entra como sempre',
      async ({ file, escolher }) => {
        const { wrapper } = montar(direto);
        escolher(wrapper);
        subiu(file);
        await leuTudo();
        expect(anexados(wrapper)).toEqual([file.name]);
      }
    );

    it('voltar e escolher de novo deixa um arquivo só', async () => {
      const { wrapper, store } = montar(direto);
      wrapper.vm.onFileUpload(embrulhar(DE_A));
      await abrir(store, 2);
      await abrir(store, 1);
      expect(anexados(wrapper)).toEqual([]);

      wrapper.vm.onFileUpload(embrulhar(DE_A));
      subiu(DE_A);
      await leuTudo();
      expect(anexados(wrapper)).toEqual(['de-a.pdf']);
    });

    it('na nota privada vale o mesmo', async () => {
      const { wrapper, store } = montar(direto);
      wrapper.vm.setReplyMode(REPLY_EDITOR_MODES.NOTE);
      await nextTick();
      wrapper.vm.onFileUpload(embrulhar(DE_A));
      subiu(DE_A);
      await leuTudo();
      expect(wrapper.vm.attachedFiles).toEqual([
        expect.objectContaining({ isPrivate: true, currentChatId: 1 }),
      ]);

      wrapper.vm.onFileUpload(embrulhar(DE_B));
      await abrir(store, 2);
      subiu(DE_B);
      await leuTudo();
      expect(anexados(wrapper)).toEqual([]);
    });

    it('escolhido na nota privada, não vira anexo da resposta ao cliente', async () => {
      const { wrapper } = montar(direto);
      wrapper.vm.setReplyMode(REPLY_EDITOR_MODES.NOTE);
      await nextTick();
      wrapper.vm.onFileUpload(embrulhar(DE_A));
      wrapper.vm.setReplyMode(REPLY_EDITOR_MODES.REPLY);
      await nextTick();
      subiu(DE_A);
      await leuTudo();
      expect(anexados(wrapper)).toEqual([]);
    });

    it('imagem marcada: a janela fica sabendo e a conversa nova não muda', async () => {
      const { wrapper, store } = montar(direto);
      const original = arquivo('image.png', 'image/png');
      const marcada = arquivo('marcada.png', 'image/png');
      wrapper.vm.onFileUpload(embrulhar(original));
      subiu(original);
      await leuTudo();
      const troca = wrapper.vm.trocarPelaMarcada(
        wrapper.vm.attachedFiles[0],
        marcada
      );
      const desfecho = expect(troca).rejects.toBeUndefined();

      await abrir(store, 2);
      subiu(marcada);
      await desfecho;
      await leuTudo();
      expect(anexados(wrapper)).toEqual([]);
    });
  });
});

describe('ReplyBox #3367: a caixa muda de modo sozinha', () => {
  const { NOTE, REPLY } = REPLY_EDITOR_MODES;
  const COM_O_ROBO = {
    status: 'pending',
    meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
  };
  const COM_A_EQUIPE = {
    status: 'open',
    meta: { sender: { id: 2 }, assignee_type: 'User' },
  };
  const INTERNO = new File(['a'], 'interno.pdf', { type: 'application/pdf' });
  const DO_CLIENTE = new File(['b'], 'proposta.pdf', {
    type: 'application/pdf',
  });
  const montar = (chat, opcoes = {}) =>
    mountWith({ inbox: { channel_type: 'Channel::Api' }, chat, ...opcoes });
  const mudar = async (store, chat) => {
    store.commit('selectChat', { ...REPLIABLE, ...chat });
    await nextTick();
    await nextTick();
  };
  const digitar = async (wrapper, texto) => {
    wrapper.vm.message = texto;
    await nextTick();
  };
  const escolher = (wrapper, file) =>
    wrapper.vm.onFileUpload({
      name: file.name,
      type: file.type,
      size: file.size,
      file,
    });
  const anexados = wrapper =>
    wrapper.vm.attachedFiles.map(
      ({ resource }) => resource.signed_id || resource.name
    );
  const anexar = async (wrapper, file) => {
    escolher(wrapper, file);
    await vi.waitFor(() => expect(anexados(wrapper)).toContain(file.name), {
      timeout: 4000,
    });
  };
  const enviados = dispatch =>
    dispatch.mock.calls
      .filter(([acao]) => acao === 'createPendingMessageAndSend')
      .map(([, payload]) => payload);
  const modo = wrapper => topPanel(wrapper).mode;
  const escolherModo = async (wrapper, novo) => {
    wrapper
      .findComponent({ name: 'ReplyTopPanel' })
      .vm.$emit('setReplyMode', novo);
    await nextTick();
  };

  beforeEach(() => {
    subidas.length = 0;
  });

  it.each(CHANNELS)(
    '$name: o robô sai no meio da nota, e o arquivo não vai para o cliente',
    async ({ inbox }) => {
      const { wrapper, store } = montar(COM_O_ROBO, { inbox });
      const dispatch = vi.spyOn(store, 'dispatch');
      await anexar(wrapper, INTERNO);

      await mudar(store, COM_A_EQUIPE);
      expect(modo(wrapper)).toBe(NOTE);
      expect(anexados(wrapper)).toEqual(['interno.pdf']);

      await wrapper.vm.onSendReply();
      const [nota, ...resto] = enviados(dispatch);
      expect(resto).toEqual([]);
      expect(nota.private).toBe(true);
      expect(nota.files).toHaveLength(1);
    }
  );

  it('só com texto, continua na nota com o texto na tela', async () => {
    const { wrapper, store } = montar(COM_O_ROBO);
    await digitar(wrapper, 'combinar o desconto');

    await mudar(store, COM_A_EQUIPE);
    expect(modo(wrapper)).toBe(NOTE);
    expect(editor(wrapper).modelValue).toBe('combinar o desconto');
    expect(store.getters['draftMessages/getReplyEditorMode']).toBe(NOTE);
  });

  it('a mesma conversa alterada no lugar também continua na nota', async () => {
    const { wrapper, store } = montar({
      ...COM_O_ROBO,
      meta: { ...COM_O_ROBO.meta },
    });
    await digitar(wrapper, 'combinar o desconto');

    store.state.chat.meta.assignee_type = 'User';
    store.state.chat.status = 'open';
    await nextTick();
    expect(modo(wrapper)).toBe(NOTE);
    expect(editor(wrapper).modelValue).toBe('combinar o desconto');
  });

  it('a pessoa escolhe Responder: a caixa vira resposta sem nada da nota', async () => {
    const { wrapper, store } = montar(COM_O_ROBO);
    await digitar(wrapper, 'combinar o desconto');
    await anexar(wrapper, INTERNO);
    await mudar(store, COM_A_EQUIPE);

    await escolherModo(wrapper, REPLY);
    expect(modo(wrapper)).toBe(REPLY);
    expect(wrapper.vm.isPrivate).toBe(false);
    expect(wrapper.vm.message).toBe('');
    expect(anexados(wrapper)).toEqual([]);

    await escolherModo(wrapper, NOTE);
    expect(wrapper.vm.message).toBe('combinar o desconto');
  });

  it('texto digitado e apagado, sem anexo, não segura a caixa na nota', async () => {
    const { wrapper, store } = montar(COM_O_ROBO);
    await digitar(wrapper, 'combinar o desconto');
    await digitar(wrapper, '');
    await mudar(store, COM_A_EQUIPE);
    expect(modo(wrapper)).toBe(REPLY);
  });

  it('anexo tirado da nota não segura a caixa', async () => {
    const { wrapper, store } = montar(COM_O_ROBO);
    await anexar(wrapper, INTERNO);
    wrapper.vm.removeAttachment([]);
    await mudar(store, COM_A_EQUIPE);
    expect(modo(wrapper)).toBe(REPLY);
  });

  it('rascunho antigo: sem mexer vira resposta; mexido, continua na nota', async () => {
    const drafts = { 'draft-1-NOTE': 'nota antiga' };
    const parado = montar(COM_O_ROBO, { drafts });
    await nextTick();
    expect(parado.wrapper.vm.message).toBe('nota antiga');
    await mudar(parado.store, COM_A_EQUIPE);
    expect(modo(parado.wrapper)).toBe(REPLY);
    expect(parado.wrapper.vm.message).toBe('');
    await escolherModo(parado.wrapper, NOTE);
    expect(parado.wrapper.vm.message).toBe('nota antiga');

    const mexido = montar(COM_O_ROBO, { drafts });
    await nextTick();
    await digitar(mexido.wrapper, 'nota antiga e mais um ponto');
    await mudar(mexido.store, COM_A_EQUIPE);
    expect(modo(mexido.wrapper)).toBe(NOTE);
  });

  it('o digitado em A não segura B, também com o robô', async () => {
    const { wrapper, store } = montar(COM_O_ROBO, {
      drafts: { 'draft-2-NOTE': 'nota antiga de B' },
    });
    await digitar(wrapper, 'combinar o desconto');
    await mudar(store, { ...COM_O_ROBO, id: 2 });
    expect(wrapper.vm.message).toBe('nota antiga de B');
    await mudar(store, { ...COM_A_EQUIPE, id: 2 });
    expect(modo(wrapper)).toBe(REPLY);
  });

  it('a nota que a pessoa escolheu antes do robô continua valendo depois dele', async () => {
    const { wrapper, store } = montar(COM_A_EQUIPE);
    await escolherModo(wrapper, NOTE);
    await mudar(store, COM_O_ROBO);
    await digitar(wrapper, 'combinar o desconto');
    await mudar(store, COM_A_EQUIPE);
    expect(modo(wrapper)).toBe(NOTE);
    await mudar(store, { ...COM_A_EQUIPE, id: 2 });
    expect(modo(wrapper)).toBe(NOTE);
  });

  it('em canal que não aceita arquivo na resposta, o da nota não se perde', async () => {
    const { wrapper, store } = montar(COM_O_ROBO, {
      inbox: { channel_type: 'Channel::TwitterProfile' },
      globalConfig: { directUploadsEnabled: true },
    });
    escolher(wrapper, INTERNO);
    await mudar(store, COM_A_EQUIPE);
    subidas[0].terminou(null, { signed_id: 'interno.pdf' });
    await vi.waitFor(
      () => expect(wrapper.vm.anexosDoOutroModo).toHaveLength(1),
      { timeout: 4000 }
    );
    expect(anexados(wrapper)).toEqual([]);
  });

  it('o áudio gravado na resposta não segura a caixa na nota', async () => {
    const { wrapper, store } = montar(COM_A_EQUIPE);
    const voz = new File(['v'], 'voz.ogg', { type: 'audio/ogg' });
    wrapper.vm.onFinishRecorder({
      name: voz.name,
      type: voz.type,
      size: voz.size,
      file: voz,
    });
    await vi.waitFor(() => expect(anexados(wrapper)).toEqual(['voz.ogg']), {
      timeout: 4000,
    });
    await mudar(store, COM_O_ROBO);
    await mudar(store, COM_A_EQUIPE);
    expect(modo(wrapper)).toBe(REPLY);
    expect(anexados(wrapper)).toEqual(['voz.ogg']);
  });

  it('pedir Responder com o robô de volta não torna a nota permanente', async () => {
    const { wrapper, store } = montar(COM_O_ROBO);
    await digitar(wrapper, 'combinar o desconto');
    await mudar(store, COM_A_EQUIPE);
    await mudar(store, COM_O_ROBO);
    wrapper.vm.setReplyMode(REPLY);
    await mudar(store, COM_A_EQUIPE);
    await mudar(store, { ...COM_A_EQUIPE, id: 2 });
    expect(modo(wrapper)).toBe(REPLY);
  });

  it('trocar o modo pela aba limpa os anexos, como hoje', async () => {
    const { wrapper } = montar(COM_A_EQUIPE);
    await anexar(wrapper, DO_CLIENTE);
    await escolherModo(wrapper, NOTE);
    expect(anexados(wrapper)).toEqual([]);
    await anexar(wrapper, INTERNO);
    await escolherModo(wrapper, REPLY);
    expect(anexados(wrapper)).toEqual([]);
  });

  it('com a nota vazia, vira resposta, como sempre', async () => {
    const { wrapper, store } = montar(COM_O_ROBO);
    await mudar(store, COM_A_EQUIPE);
    expect(modo(wrapper)).toBe(REPLY);
    expect(wrapper.vm.isPrivate).toBe(false);
  });

  it('a nota segurada não passa para a conversa seguinte', async () => {
    const { wrapper, store } = montar(COM_O_ROBO);
    await digitar(wrapper, 'combinar o desconto');
    await mudar(store, COM_A_EQUIPE);

    await mudar(store, { ...COM_A_EQUIPE, id: 2 });
    expect(modo(wrapper)).toBe(REPLY);
    expect(wrapper.vm.isPrivate).toBe(false);
    expect(wrapper.vm.message).toBe('');
  });

  it('sair direto da conversa com o robô para outra abre em resposta', async () => {
    const { wrapper, store } = montar(COM_O_ROBO, {
      drafts: { 'draft-2-REPLY': 'bom dia' },
    });
    await digitar(wrapper, 'combinar o desconto');
    await mudar(store, { ...COM_A_EQUIPE, id: 2 });
    expect(modo(wrapper)).toBe(REPLY);
    expect(wrapper.vm.message).toBe('bom dia');
  });

  it('a nota escolhida pela pessoa continua valendo na conversa seguinte', async () => {
    const { wrapper, store } = montar(COM_A_EQUIPE);
    await escolherModo(wrapper, NOTE);
    await mudar(store, { ...COM_A_EQUIPE, id: 2 });
    expect(modo(wrapper)).toBe(NOTE);
  });

  it.each(CHANNELS)(
    '$name: o robô assume no meio da resposta, e o arquivo do cliente espera a resposta voltar',
    async ({ inbox }) => {
      const { wrapper, store } = montar(COM_A_EQUIPE, { inbox });
      const dispatch = vi.spyOn(store, 'dispatch');
      await digitar(wrapper, 'segue a proposta');
      await anexar(wrapper, DO_CLIENTE);

      await mudar(store, COM_O_ROBO);
      expect(wrapper.vm.isPrivate).toBe(true);
      expect(wrapper.vm.message).toBe('');
      expect(anexados(wrapper)).toEqual([]);

      await digitar(wrapper, 'avisar o gerente');
      await anexar(wrapper, INTERNO);
      await wrapper.vm.onSendReply();
      expect(enviados(dispatch)).toEqual([
        expect.objectContaining({ private: true, files: [INTERNO] }),
      ]);

      await mudar(store, COM_A_EQUIPE);
      expect(modo(wrapper)).toBe(REPLY);
      expect(wrapper.vm.message).toBe('segue a proposta');
      expect(anexados(wrapper)).toEqual(['proposta.pdf']);
    }
  );

  it('o arquivo guardado da resposta não passa para outra conversa', async () => {
    const { wrapper, store } = montar(COM_A_EQUIPE);
    await anexar(wrapper, DO_CLIENTE);
    await mudar(store, COM_O_ROBO);
    await mudar(store, { ...COM_A_EQUIPE, id: 2 });
    expect(anexados(wrapper)).toEqual([]);
  });

  describe.each([
    { como: 'subindo', direto: true },
    { como: 'sendo lido', direto: false },
  ])('arquivo da nota ainda $como quando o robô sai', ({ direto }) => {
    it.each(CHANNELS)(
      '$name: espera na nota e não sai para o cliente',
      async ({ inbox }) => {
        const { wrapper, store } = montar(COM_O_ROBO, {
          inbox,
          globalConfig: { directUploadsEnabled: direto },
        });
        const dispatch = vi.spyOn(store, 'dispatch');
        escolher(wrapper, INTERNO);
        store.commit('selectChat', { ...REPLIABLE, ...COM_A_EQUIPE });
        await nextTick();
        subidas.forEach(({ terminou }) =>
          terminou(null, { signed_id: 'interno.pdf' })
        );
        await vi.waitFor(
          () => expect(wrapper.vm.anexosDoOutroModo).toHaveLength(1),
          { timeout: 4000 }
        );
        expect(modo(wrapper)).toBe(REPLY);
        expect(anexados(wrapper)).toEqual([]);

        await digitar(wrapper, 'bom dia');
        await wrapper.vm.onSendReply();
        const [resposta, ...resto] = enviados(dispatch);
        expect(resto).toEqual([]);
        expect(resposta.private).toBe(false);
        expect(resposta.files || []).toEqual([]);

        await escolherModo(wrapper, NOTE);
        expect(anexados(wrapper)).toEqual(['interno.pdf']);
      }
    );
  });
});

// Muda o que o #1702 exigia. Lá, trocar de conversa esquecia o pedido da seta, para o áudio
// nunca sair na conversa errada, e ele se perdia sem aviso. Agora o destino fica guardado ao
// apertar a seta: o áudio sai para a conversa em que foi gravado, e só para ela.
describe('ReplyBox #3367: o áudio da seta sai para a conversa em que foi gravado', () => {
  const { NOTE, REPLY } = REPLY_EDITOR_MODES;
  const WHATSAPP = { channel_type: 'Channel::Whatsapp' };
  const FICAR = 'ficar_com_a_conversa_ao_enviar';
  const COM_O_ROBO = {
    status: 'pending',
    meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
  };
  const voz = nome => new File([nome], nome, { type: 'audio/ogg' });
  const VOZ = voz('voz.ogg');
  const VOZ_DE_B = voz('voz-de-b.ogg');
  const embrulhar = file => ({
    name: file.name,
    type: file.type,
    size: file.size,
    file,
  });

  const leituras = [];
  const paradas = [];
  const avisos = [];
  const rolagens = [];
  const avisou = ({ message }) => avisos.push(message);
  const rolou = () => rolagens.push(1);
  beforeEach(() => {
    [subidas, leituras, paradas, avisos, rolagens].forEach(lista => {
      lista.length = 0;
    });
    LocalStorage.clearAll();
    emitter.on('newToastMessage', avisou);
    emitter.on(BUS_EVENTS.SCROLL_TO_MESSAGE, rolou);
    const ler = FileReader.prototype.readAsDataURL;
    vi.spyOn(FileReader.prototype, 'readAsDataURL').mockImplementation(
      function lerEAvisar(file) {
        leituras.push(
          new Promise(resolve => {
            this.addEventListener('loadend', resolve);
          })
        );
        ler.call(this, file);
      }
    );
  });
  afterEach(() => {
    emitter.off('newToastMessage', avisou);
    emitter.off(BUS_EVENTS.SCROLL_TO_MESSAGE, rolou);
    vi.restoreAllMocks();
  });
  const assentar = async () => {
    await Promise.all(leituras);
    await flushPromises();
  };

  // O gravador de verdade termina depois: o teste decide quando o áudio fica pronto.
  const GRAVADOR = {
    name: 'AudioRecorder',
    template: '<div />',
    methods: {
      stopRecording(aoSair) {
        paradas.push(aoSair);
      },
    },
  };
  const montar = async ({
    direto = true,
    inbox = WHATSAPP,
    responder = () => Promise.resolve({}),
    ...opcoes
  } = {}) => {
    const { wrapper, store } = mountWith({
      inbox,
      globalConfig: { directUploadsEnabled: direto },
      stubs: { AudioRecorder: GRAVADOR },
      ...opcoes,
    });
    const original = store.dispatch.bind(store);
    const dispatch = vi
      .spyOn(store, 'dispatch')
      .mockImplementation((nome, payload) =>
        nome.startsWith('draftMessages/')
          ? original(nome, payload)
          : responder(nome, payload)
      );
    await nextTick();
    return { wrapper, store, dispatch };
  };
  const abrir = async (store, id, chat = {}) => {
    store.commit('selectChat', { ...REPLIABLE, ...chat, id });
    await nextTick();
    await nextTick();
  };
  const gravar = async wrapper => {
    wrapper.vm.toggleAudioRecorder();
    await nextTick();
  };
  const seta = async wrapper => {
    await gravar(wrapper);
    wrapper.vm.enviarGravacao();
  };
  const terminou = (wrapper, file = VOZ) =>
    wrapper.vm.onFinishRecorder(embrulhar(file));
  const subiu = (file = VOZ, erro = null) =>
    subidas
      .filter(subida => subida.file === file)
      .forEach(subida => subida.terminou(erro, { signed_id: file.name }));
  const enviados = dispatch =>
    dispatch.mock.calls
      .filter(([acao]) => acao === 'createPendingMessageAndSend')
      .map(([, { files = [], ...payload }]) => ({
        ...payload,
        files: files.map(file => file.name || file),
      }));
  const destinos = dispatch =>
    enviados(dispatch).map(({ conversationId, files }) => [
      conversationId,
      ...files,
    ]);

  describe.each([
    { modo: 'com envio direto', direto: true },
    { modo: 'sem envio direto', direto: false },
  ])('$modo', ({ direto }) => {
    it('troca de conversa: só o áudio sai, para a conversa dele', async () => {
      const { wrapper, store, dispatch } = await montar({
        direto,
        drafts: { 'draft-2-REPLY': 'rascunho de B' },
      });
      wrapper.vm.message = 'texto de A';
      wrapper.vm.crmSubjectCardId = 5;
      wrapper.vm.inReplyTo = { id: 3 };
      await seta(wrapper);
      terminou(wrapper);

      await abrir(store, 2);
      wrapper.vm.crmSubjectCardId = 8;
      wrapper.vm.inReplyTo = { id: 4 };
      wrapper.vm.attachedFiles = [{ resource: { name: 'de-b.pdf' } }];
      rolagens.length = 0;
      subiu();
      await assentar();

      expect(enviados(dispatch)).toEqual([
        expect.objectContaining({
          conversationId: 1,
          files: ['voz.ogg'],
          message: '',
          private: false,
          contentAttributes: { in_reply_to: 3, crm_card_id: 5 },
        }),
      ]);
      expect(wrapper.vm.message).toBe('rascunho de B');
      expect(wrapper.vm.attachedFiles).toHaveLength(1);
      expect(wrapper.vm.inReplyTo).toEqual({ id: 4 });
      expect(store.state.drafts['draft-1-REPLY']).toBe('texto de A');
      expect(store.state.drafts['draft-2-REPLY']).toBe('rascunho de B');
      expect(rolagens).toEqual([]);
      expect(avisos).toEqual([]);
    });

    it.each([
      ['A, B, C', [2, 3]],
      ['A, B, A', [2, 1]],
      ['A, B, A, B', [2, 1, 2]],
    ])('%s: sai uma vez, para A', async (_nome, caminho) => {
      const { wrapper, store, dispatch } = await montar({ direto });
      await seta(wrapper);
      terminou(wrapper);
      for (let i = 0; i < caminho.length; i += 1) {
        // eslint-disable-next-line no-await-in-loop
        await abrir(store, caminho[i]);
      }
      subiu();
      await assentar();
      expect(destinos(dispatch)).toEqual([[1, 'voz.ogg']]);
    });

    it('outra gravação começada no meio: cada áudio na sua conversa', async () => {
      const { wrapper, store, dispatch } = await montar({ direto });
      await seta(wrapper);
      terminou(wrapper);
      await abrir(store, 2);
      await seta(wrapper);
      subiu();
      await assentar();
      expect(destinos(dispatch)).toEqual([[1, 'voz.ogg']]);
      expect(wrapper.vm.isRecordingAudio).toBe(true);

      terminou(wrapper, VOZ_DE_B);
      subiu(VOZ_DE_B);
      await assentar();
      expect(destinos(dispatch)).toEqual([
        [1, 'voz.ogg'],
        [2, 'voz-de-b.ogg'],
      ]);
    });

    it('sai antes de o áudio ser preparado: ele ainda vai para a conversa dele', async () => {
      const { wrapper, store, dispatch } = await montar({ direto });
      await seta(wrapper);
      await abrir(store, 2);
      await seta(wrapper);
      const [deA, deB] = paradas;

      await abrir(store, 3);
      deB(embrulhar(VOZ_DE_B));
      deA(embrulhar(VOZ));
      subiu();
      subiu(VOZ_DE_B);
      await assentar();
      expect(destinos(dispatch).sort()).toEqual([
        [1, 'voz.ogg'],
        [2, 'voz-de-b.ogg'],
      ]);
    });

    it.each([
      ['lista e outra conversa', 2],
      ['lista e a mesma conversa', 1],
    ])('%s: sai para a dele, sem o texto', async (_nome, id) => {
      const { wrapper, store, dispatch } = await montar({ direto });
      wrapper.vm.message = 'texto de A';
      await seta(wrapper);
      terminou(wrapper);
      wrapper.unmount();
      await abrir(store, id);
      subiu();
      await assentar();
      expect(enviados(dispatch)).toEqual([
        expect.objectContaining({
          conversationId: 1,
          files: ['voz.ogg'],
          message: '',
        }),
      ]);
    });

    it('sobe no instante da troca, antes de a tela mudar: sai só para a dele', async () => {
      const { wrapper, store, dispatch } = await montar({ direto });
      wrapper.vm.message = 'texto de A';
      await seta(wrapper);
      terminou(wrapper);
      store.commit('selectChat', { ...REPLIABLE, id: 2 });
      subiu();
      await assentar();
      expect(enviados(dispatch)).toEqual([
        expect.objectContaining({
          conversationId: 1,
          files: ['voz.ogg'],
          message: '',
        }),
      ]);
      expect(wrapper.vm.attachedFiles).toEqual([]);
    });

    it('a caixa vira nota porque o prazo de resposta acabou: não vai na nota', async () => {
      const { wrapper, store, dispatch } = await montar({
        direto,
        inbox: { channel_type: 'Channel::Instagram' },
      });
      await seta(wrapper);
      terminou(wrapper);
      await abrir(store, 1, { can_reply: false });
      expect(wrapper.vm.isPrivate).toBe(true);
      subiu();
      await assentar();
      expect(enviados(dispatch)).toEqual([
        expect.objectContaining({ conversationId: 1, private: false }),
      ]);
      expect(wrapper.vm.attachedFiles).toEqual([]);
      expect(wrapper.vm.isRecordingAudio).toBe(false);
    });

    it('na mesma conversa, sai como sempre, com o texto da caixa', async () => {
      const { wrapper, dispatch } = await montar({ direto });
      wrapper.vm.message = 'texto de A';
      await seta(wrapper);
      terminou(wrapper);
      subiu();
      await assentar();
      expect(enviados(dispatch)).toEqual([
        expect.objectContaining({
          conversationId: 1,
          files: ['voz.ogg'],
          message: 'texto de A',
        }),
      ]);
      expect(wrapper.vm.isRecordingAudio).toBe(false);
      expect(wrapper.vm.message).toBe('');
    });

    it('sem a seta, não sai sozinho', async () => {
      const { wrapper, store, dispatch } = await montar({ direto });
      await gravar(wrapper);
      terminou(wrapper);
      await abrir(store, 2);
      subiu();
      await assentar();
      expect(enviados(dispatch)).toEqual([]);
      expect(wrapper.vm.attachedFiles).toEqual([]);
    });

    it('cancelado na lixeira, não sai nem fica anexado', async () => {
      const { wrapper, dispatch } = await montar({ direto });
      await seta(wrapper);
      terminou(wrapper);
      wrapper.vm.cancelarGravacao();
      subiu();
      await assentar();
      paradas[0](embrulhar(VOZ));
      expect(enviados(dispatch)).toEqual([]);
      expect(wrapper.vm.attachedFiles).toEqual([]);
    });

    it('o robô assume depois da seta: sai só o áudio para o cliente, e a nota continua nota', async () => {
      const { wrapper, store, dispatch } = await montar({ direto });
      wrapper.vm.message = 'texto de A';
      await seta(wrapper);
      terminou(wrapper);
      await abrir(store, 1, COM_O_ROBO);
      wrapper.vm.message = 'nota';
      await nextTick();
      subiu();
      await assentar();
      expect(enviados(dispatch)).toEqual([
        expect.objectContaining({
          conversationId: 1,
          private: false,
          files: ['voz.ogg'],
          message: '',
        }),
      ]);
      expect(wrapper.vm.message).toBe('nota');
      expect(wrapper.vm.isRecordingAudio).toBe(false);
    });

    it('o robô assume com o áudio gravado sem a seta: ele espera a resposta', async () => {
      const { wrapper, store, dispatch } = await montar({ direto });
      await gravar(wrapper);
      terminou(wrapper);
      subiu();
      await assentar();
      expect(wrapper.vm.attachedFiles).toHaveLength(1);

      await abrir(store, 1, COM_O_ROBO);
      expect(wrapper.vm.isRecordingAudio).toBe(false);
      wrapper.vm.message = 'nota';
      await nextTick();
      await wrapper.vm.onSendReply();
      expect(enviados(dispatch)).toEqual([
        expect.objectContaining({ private: true, message: 'nota', files: [] }),
      ]);

      await abrir(store, 1);
      expect(wrapper.vm.isPrivate).toBe(false);
      expect(wrapper.vm.isRecordingAudio).toBe(false);
      expect(wrapper.vm.attachedFiles).toEqual([
        expect.objectContaining({ isVoiceMessage: true, semGravador: true }),
      ]);
      await gravar(wrapper);
      wrapper.vm.cancelarGravacao();
      expect(wrapper.vm.attachedFiles).toHaveLength(1);
    });

    it('o robô assume com o áudio sem a seta ainda subindo: não entra na nota', async () => {
      const { wrapper, store, dispatch } = await montar({ direto });
      await gravar(wrapper);
      terminou(wrapper);
      await abrir(store, 1, COM_O_ROBO);
      subiu();
      await assentar();
      expect(wrapper.vm.attachedFiles).toEqual([]);
      wrapper.vm.message = 'nota';
      await nextTick();
      await wrapper.vm.onSendReply();
      expect(enviados(dispatch)).toEqual([
        expect.objectContaining({ private: true, message: 'nota', files: [] }),
      ]);

      await abrir(store, 1);
      expect(wrapper.vm.attachedFiles).toEqual([
        expect.objectContaining({ isVoiceMessage: true, semGravador: true }),
      ]);
    });

    it('o robô assume e sai enquanto o áudio sobe: ele aparece entre os anexos', async () => {
      const { wrapper, store, dispatch } = await montar({ direto });
      await gravar(wrapper);
      terminou(wrapper);
      await abrir(store, 1, COM_O_ROBO);
      await abrir(store, 1);
      subiu();
      await assentar();
      expect(wrapper.vm.isRecordingAudio).toBe(false);
      expect(wrapper.vm.attachedFiles).toEqual([
        expect.objectContaining({ isVoiceMessage: true, semGravador: true }),
      ]);
      expect(enviados(dispatch)).toEqual([]);
    });

    it('descartado no microfone enquanto sobe: não sai com a próxima mensagem', async () => {
      const { wrapper, dispatch } = await montar({ direto });
      await gravar(wrapper);
      terminou(wrapper);
      wrapper.vm.toggleAudioRecorder();
      subiu();
      await assentar();
      wrapper.vm.message = 'ok';
      await nextTick();
      await wrapper.vm.onSendReply();
      expect(enviados(dispatch)).toEqual([
        expect.objectContaining({ message: 'ok', files: [] }),
      ]);
    });

    it.each([
      ['e fica na conversa', 1],
      ['e sai da conversa', 2],
    ])(
      'a gravação parou sozinha, a pessoa aperta a seta enquanto sobe %s: sai',
      async (_nome, id) => {
        const { wrapper, store, dispatch } = await montar({ direto });
        await gravar(wrapper);
        terminou(wrapper);
        wrapper.vm.enviarGravacao();
        if (id !== 1) await abrir(store, id);
        subiu();
        await assentar();
        expect(destinos(dispatch)).toEqual([[1, 'voz.ogg']]);
      }
    );

    it('a gravação parou sozinha e já subiu: a seta envia, uma vez', async () => {
      const { wrapper, dispatch } = await montar({ direto });
      await gravar(wrapper);
      terminou(wrapper);
      subiu();
      await assentar();
      expect(enviados(dispatch)).toEqual([]);
      wrapper.vm.enviarGravacao();
      await assentar();
      expect(destinos(dispatch)).toEqual([[1, 'voz.ogg']]);
      expect(wrapper.vm.attachedFiles).toEqual([]);
    });

    it('a conversa aberta não aceita arquivo: o áudio sai para a dele', async () => {
      const { wrapper, store, dispatch } = await montar({
        direto,
        inboxes: { 1: WHATSAPP, 2: { channel_type: 'Channel::Tiktok' } },
      });
      await seta(wrapper);
      terminou(wrapper);
      await abrir(store, 2, {
        inbox_id: 2,
        additional_attributes: { tiktok_capabilities: { image_send: false } },
      });
      expect(wrapper.vm.showFileUpload).toBe(false);
      subiu();
      await assentar();
      expect(destinos(dispatch)).toEqual([[1, 'voz.ogg']]);
      expect(avisos).toEqual([]);
    });

    it('a pessoa abre a nota depois da seta: sai só o áudio, para o cliente', async () => {
      const { wrapper, dispatch } = await montar({ direto });
      await seta(wrapper);
      terminou(wrapper);
      wrapper.vm.setReplyMode(NOTE);
      await nextTick();
      wrapper.vm.setReplyMode(REPLY);
      subiu();
      await assentar();
      expect(enviados(dispatch)).toEqual([
        expect.objectContaining({ conversationId: 1, private: false }),
      ]);
    });
  });

  it('sobe pela conversa dele, com o limite da caixa dela', async () => {
    const { wrapper, store } = await montar({
      inboxes: { 1: WHATSAPP, 2: { channel_type: 'Channel::Api' } },
    });
    const limite = vi.spyOn(wrapper.vm, 'maxSizeFor');
    await seta(wrapper);
    await abrir(store, 2, { inbox_id: 2 });
    paradas[0](embrulhar(VOZ));
    expect(subidas[0].url).toContain('/conversations/1/direct_uploads');
    expect(limite.mock.calls[0][1]).toMatchObject({
      inbox: { channel_type: 'Channel::Whatsapp' },
      privada: false,
    });
  });

  it.each(
    CHANNELS.flatMap(canal => [
      { ...canal, direto: true },
      { ...canal, direto: false },
    ])
  )(
    '$name (envio direto: $direto): o mesmo pedido de quando a conversa está aberta',
    async ({ inbox, direto }) => {
      const enviar = async sair => {
        const { wrapper, store, dispatch } = await montar({ inbox, direto });
        await seta(wrapper);
        terminou(wrapper);
        if (sair) await abrir(store, 2);
        subiu();
        await assentar();
        const [{ documentIndexes, ...payload }] = enviados(dispatch);
        subidas.length = 0;
        return payload;
      };
      expect(await enviar(true)).toEqual(await enviar(false));
    }
  );

  it('a subida falha com outra conversa aberta: usa o aviso de falha, e nada sai', async () => {
    const { wrapper, store, dispatch } = await montar();
    await seta(wrapper);
    terminou(wrapper);
    await abrir(store, 2);
    subiu(VOZ, 'sem rede');
    await assentar();
    expect(avisos).toEqual(['CONVERSATION.MESSAGE_ERROR']);
    expect(enviados(dispatch)).toEqual([]);
  });

  it('o prazo do WhatsApp vence na conversa aberta: não sai, e avisa', async () => {
    const { wrapper, store, dispatch } = await montar();
    const chave = LOCAL_STORAGE_KEYS.MESSAGE_REPLY_TO;
    LocalStorage.updateJsonStore(chave, 1, 3);
    wrapper.vm.inReplyTo = { id: 3 };
    await seta(wrapper);
    terminou(wrapper);
    await abrir(store, 1, { can_reply: false });
    subiu();
    await assentar();
    expect(enviados(dispatch)).toEqual([]);
    expect(avisos).toEqual(['CONVERSATION.MESSAGE_ERROR']);
    await abrir(store, 2);
    expect(LocalStorage.getFromJsonStore(chave, 1)).toBe(3);
  });

  it('maior que o limite da caixa dele: avisa, não sobe e não sai', async () => {
    const { wrapper, store, dispatch } = await montar();
    vi.spyOn(wrapper.vm, 'maxSizeFor').mockReturnValue(0);
    const grande = { ...embrulhar(VOZ), size: 5 * 1024 * 1024 };
    await seta(wrapper);
    await abrir(store, 2);
    paradas[0](grande);
    expect(avisos).toHaveLength(1);
    expect(subidas).toEqual([]);
    expect(enviados(dispatch)).toEqual([]);
  });

  it('a subida falha na mesma conversa: avisa como hoje, e a escolha e a citação ficam', async () => {
    const { wrapper, store, dispatch } = await montar({
      features: [FICAR],
      chat: {
        meta: {
          sender: { id: 2 },
          assignee: { id: 9, name: 'Ana' },
          assignee_type: 'User',
        },
      },
    });
    const chave = LOCAL_STORAGE_KEYS.MESSAGE_REPLY_TO;
    LocalStorage.updateJsonStore(chave, 1, 3);
    wrapper.vm.inReplyTo = { id: 3 };
    wrapper.vm.ficar.alternar();
    await seta(wrapper);
    terminou(wrapper);
    subiu(VOZ, 'sem rede');
    wrapper.vm.enviarGravacao();
    await abrir(store, 2);
    expect(avisos).toEqual(['sem rede']);
    expect(enviados(dispatch)).toEqual([]);
    expect(store.state.drafts['ficar-1']).toMatchObject({ ligada: true });
    expect(LocalStorage.getFromJsonStore(chave, 1)).toBe(3);
  });

  it('o áudio não pôde ser preparado: usa o aviso de falha', async () => {
    const { wrapper, store, dispatch } = await montar();
    await seta(wrapper);
    await abrir(store, 2);
    paradas[0]();
    expect(avisos).toEqual(['CONVERSATION.MESSAGE_ERROR']);
    expect(enviados(dispatch)).toEqual([]);
  });

  it.each([
    ['com a caixa aberta', false],
    ['com a caixa fechada', true],
  ])('outra conta aberta, %s: não sai, e avisa', async (_nome, fechada) => {
    const { wrapper, store, dispatch } = await montar();
    await seta(wrapper);
    terminou(wrapper);
    if (fechada) wrapper.unmount();
    store.state.conta = 99;
    subiu();
    await assentar();
    expect(enviados(dispatch)).toEqual([]);
    expect(avisos).toEqual(['CONVERSATION.MESSAGE_ERROR']);
  });

  describe('ficar com a conversa (#2067)', () => {
    const ANA = { assignee: { id: 9, name: 'Ana' }, assignee_type: 'User' };
    const sairDepoisDaSeta = async (responder, erro = null) => {
      const { wrapper, store, dispatch } = await montar({
        features: [FICAR],
        chat: { meta: { sender: { id: 2 }, ...ANA } },
        responder,
      });
      wrapper.vm.ficar.alternar();
      await seta(wrapper);
      terminou(wrapper);
      await abrir(store, 2);
      expect(store.state.drafts['ficar-1']).toBeUndefined();
      subiu(VOZ, erro);
      await assentar();
      return { store, dispatch };
    };

    it('leva a escolha e o dono da conversa dele, e relê essa conversa', async () => {
      const { dispatch } = await sairDepoisDaSeta();
      expect(enviados(dispatch)).toEqual([
        expect.objectContaining({
          conversationId: 1,
          ficarComAConversa: true,
          ficarComAConversaDe: { tipo: 'pessoa', id: 9 },
        }),
      ]);
      expect(dispatch).toHaveBeenCalledWith('getConversation', 1);
    });

    it('o envio falha: avisa, e a escolha volta para a conversa dele', async () => {
      const { store } = await sairDepoisDaSeta(nome =>
        nome === 'createPendingMessageAndSend'
          ? Promise.reject(new Error('x'))
          : Promise.resolve({})
      );
      expect(avisos).toEqual(['CONVERSATION.MESSAGE_ERROR']);
      expect(store.state.drafts['ficar-1']).toMatchObject({ ligada: true });
      expect(store.state.drafts['ficar-2']).toBeUndefined();
    });

    it('maior que o limite: a escolha volta para a conversa dele', async () => {
      const { wrapper, store } = await montar({
        features: [FICAR],
        chat: { meta: { sender: { id: 2 }, ...ANA } },
      });
      vi.spyOn(wrapper.vm, 'maxSizeFor').mockReturnValue(0);
      wrapper.vm.ficar.alternar();
      await seta(wrapper);
      await abrir(store, 2);
      expect(store.state.drafts['ficar-1']).toBeUndefined();
      paradas[0]({ ...embrulhar(VOZ), size: 5 * 1024 * 1024 });
      expect(store.state.drafts['ficar-1']).toMatchObject({ ligada: true });
    });

    it('a subida falha: avisa, e a escolha volta para a conversa dele', async () => {
      const { store, dispatch } = await sairDepoisDaSeta(undefined, 'sem rede');
      expect(avisos).toEqual(['CONVERSATION.MESSAGE_ERROR']);
      expect(enviados(dispatch)).toEqual([]);
      expect(store.state.drafts['ficar-1']).toMatchObject({ ligada: true });
    });
  });

  it('a nota aberta depois da seta tira a citação que já foi no áudio', async () => {
    const citada = { id: 3 };
    const { wrapper, dispatch } = await montar({
      chat: { messages: [citada] },
    });
    LocalStorage.updateJsonStore(LOCAL_STORAGE_KEYS.MESSAGE_REPLY_TO, 1, 3);
    emitter.emit(BUS_EVENTS.TOGGLE_REPLY_TO_MESSAGE);
    expect(wrapper.vm.inReplyTo).toMatchObject(citada);
    await seta(wrapper);
    terminou(wrapper);
    wrapper.vm.setReplyMode(NOTE);
    await nextTick();
    expect(wrapper.vm.inReplyTo).toBeUndefined();
    subiu();
    await assentar();
    expect(enviados(dispatch)).toEqual([
      expect.objectContaining({ contentAttributes: { in_reply_to: 3 } }),
    ]);
  });

  it('a citação usada pelo áudio não volta ao reabrir a conversa', async () => {
    const { wrapper, store } = await montar();
    const chave = LOCAL_STORAGE_KEYS.MESSAGE_REPLY_TO;
    LocalStorage.updateJsonStore(chave, 1, 3);
    LocalStorage.updateJsonStore(chave, 2, 4);
    wrapper.vm.inReplyTo = { id: 3 };
    await seta(wrapper);
    await abrir(store, 2);
    expect(LocalStorage.getFromJsonStore(chave, 1)).toBeNull();
    expect(LocalStorage.getFromJsonStore(chave, 2)).toBe(4);
  });
});
