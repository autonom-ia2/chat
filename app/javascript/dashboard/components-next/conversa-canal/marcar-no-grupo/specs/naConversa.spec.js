// #3329 na conversa de verdade: o campo de escrever, o envio e o balão.
import { flushPromises, mount, shallowMount } from '@vue/test-utils';
import { defineComponent, h, nextTick, reactive, ref } from 'vue';
import { createStore } from 'vuex';
import VueDOMPurifyHTML from 'vue-dompurify-html';
import PessoasDoGrupoAPI from 'dashboard/api/pessoasDoGrupo';
import Editor from 'dashboard/components/widgets/WootWriter/Editor.vue';
import ReplyBox from 'dashboard/components/widgets/conversation/ReplyBox.vue';
import { REPLY_EDITOR_MODES } from 'dashboard/components/widgets/WootWriter/constants';
import FormattedContent from 'next/message/bubbles/Text/FormattedContent.vue';
import { MESSAGE_VARIANTS } from 'next/message/constants';
import { LOCAL_STORAGE_KEYS } from 'dashboard/constants/localStorage';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { LocalStorage } from 'shared/helpers/localStorage';
import { emitter } from 'shared/helpers/mitt';
import { escreverOpcao } from '../../opcaoNaResposta';
import AvisoSemPessoas from '../AvisoSemPessoas.vue';
import PessoasDoGrupo from '../PessoasDoGrupo.vue';

const contexto = vi.hoisted(() => ({ valor: {} }));
vi.mock('next/message/provider.js', async original => ({
  ...(await original()),
  useMessageContext: () => contexto.valor,
}));
vi.mock('dashboard/composables/useCaptain', () => ({
  useCaptain: () => ({ captainTasksEnabled: { value: false } }),
}));

// jsdom não tem layout; o ProseMirror mede o cursor pelos retângulos do Range.
const zero = { top: 0, bottom: 0, left: 0, right: 0, width: 0, height: 0 };
Range.prototype.getClientRects = () => [zero];
Range.prototype.getBoundingClientRect = () => zero;

const ANA = { id: '1@lid', rotulo: '@Ana Souza' };

describe('o campo de escrever', () => {
  const abrir = async props => {
    const grupo = reactive({
      pessoas: [{ ...ANA, nome: 'Ana Souza', telefone: '', digitos: '' }],
      falhou: false,
      escolhidas: [],
      carregar: vi.fn(),
      escolher: pessoa => grupo.escolhidas.push(pessoa),
      rotulos: () => grupo.escolhidas.map(({ rotulo }) => rotulo),
    });
    const campo = mount(Editor, {
      props: {
        modelValue: '',
        channelType: 'Channel::Api',
        conversationId: 1,
        editorId: 'draft-1-REPLY',
        grupo,
        ...props,
      },
      global: {
        plugins: [
          createStore({
            getters: {
              getUISettings: () => ({}),
              'globalConfig/get': () => ({}),
              'accounts/isRTL': () => false,
              'agents/getVerifiedAgents': () => [],
              'teams/getTeams': () => [],
              getCurrentUserID: () => 7,
            },
          }),
        ],
        stubs: { TagAgents: true, PessoasDoGrupo: true },
        mocks: { $t: chave => chave },
      },
      attachTo: document.body,
    });
    await flushPromises();
    await campo.setProps({ modelValue: 'oi @an' });
    await flushPromises();
    return campo;
  };

  it('na resposta, o @ abre as pessoas do grupo, e a escolhida entra azul', async () => {
    const campo = await abrir();
    const lista = campo.findComponent(PessoasDoGrupo);
    expect(lista.props('searchKey')).toBe('an');
    // Com a lista aberta, o Enter e o botão de enviar não enviam.
    expect(campo.emitted('toggleUserMention').at(-1)).toEqual([true]);

    lista.vm.$emit('select', ANA);
    await flushPromises();
    expect(campo.emitted('update:modelValue').at(-1)[0].trim()).toBe(
      'oi @Ana Souza'
    );
    expect(campo.find('.ProseMirror .text-n-blue-11').text()).toBe(
      '@Ana Souza'
    );
    expect(campo.findComponent(PessoasDoGrupo).exists()).toBe(false);
    expect(campo.emitted('toggleUserMention').at(-1)).toEqual([false]);
    campo.unmount();
  });

  it('na nota privada, o @ continua sendo da equipe', async () => {
    const campo = await abrir({ isPrivate: true });
    expect(campo.findComponent(PessoasDoGrupo).exists()).toBe(false);
    expect(campo.findComponent({ name: 'TagAgents' }).exists()).toBe(true);
    campo.unmount();
  });

  it('a opção tocada na lista que chegou continua igual ao título (#3327)', async () => {
    LocalStorage.updateJsonStore(LOCAL_STORAGE_KEYS.MESSAGE_REPLY_TO, 1, 2);
    const campo = await abrir({ enableInsertEvents: true });
    campo.findComponent(PessoasDoGrupo).vm.$emit('select', ANA);
    await flushPromises();
    escreverOpcao({ conversa: 1, mensagem: 2, titulo: '1. *Vendas*' });
    await flushPromises();

    const [texto] = campo.emitted('update:modelValue').at(-1);
    expect(texto.split('\n').filter(Boolean)).toEqual([
      'oi @Ana Souza ',
      '1. *Vendas*',
    ]);
    expect(campo.find('.ProseMirror .text-n-blue-11').text()).toBe(
      '@Ana Souza'
    );
    campo.unmount();
    localStorage.clear();
  });

  it('fora de grupo, o @ não abre nada, como antes', async () => {
    const campo = await abrir({ grupo: null });
    expect(campo.findComponent(PessoasDoGrupo).exists()).toBe(false);
    expect(campo.findComponent({ name: 'TagAgents' }).exists()).toBe(false);
    expect(campo.emitted('toggleUserMention')).toBeUndefined();
    campo.unmount();
  });
});

describe('a resposta', () => {
  const enviadas = [];
  const modo = ref(REPLY_EDITOR_MODES.REPLY);
  const montar = ({ chat = {}, inbox = {}, flag = true } = {}) => {
    const conversa = {
      id: 1,
      inbox_id: 1,
      can_reply: true,
      status: 'open',
      meta: { sender: { id: 2 } },
      messages: [],
      whatsapp_api_group: true,
      ...chat,
    };
    const store = createStore({
      actions: {
        'draftMessages/setReplyEditorMode': (_, { mode }) => {
          modo.value = mode;
        },
        'draftMessages/set': () => {},
        'draftMessages/delete': () => {},
        createPendingMessageAndSend: (_, payload) => enviadas.push(payload),
      },
      getters: {
        getSelectedChat: () => conversa,
        getConversationById: () => () => conversa,
        getCurrentUser: () => ({ id: 7, name: 'Agente', accounts: [] }),
        getCurrentAccountId: () => 1,
        getMessageSignature: () => '',
        getUISettings: () => ({}),
        getLastEmailInSelectedChat: () => null,
        'globalConfig/get': () => ({}),
        'globalConfig/isMetaMessageSendingDisabled': () => false,
        'inboxes/getInbox': () => () => ({
          id: 1,
          channel_type: 'Channel::Api',
          waha_provider: true,
          ...inbox,
        }),
        'inboxes/getWhatsAppTemplates': () => () => [],
        'contacts/getContact': () => () => ({}),
        'draftMessages/get': () => () => '',
        'draftMessages/getReplyEditorMode': () => modo.value,
        'accounts/isFeatureEnabledonAccount': () => (_conta, nome) =>
          nome === 'whatsapp_rich_native' && flag,
        'accounts/getAccount': () => () => ({}),
        'portals/allPortals': () => [],
        'integrations/getUIFlags': () => ({ isFetching: false }),
      },
    });
    return shallowMount(ReplyBox, {
      global: {
        plugins: [store],
        mocks: { $t: chave => chave },
        stubs: { WootConfirmModal: true },
      },
    });
  };
  const enviar = async (tela, message) => {
    tela.vm.grupoParaMarcar?.escolher(ANA);
    tela.vm.message = message;
    await nextTick();
    tela.vm.confirmOnSendReply();
    await flushPromises();
    return enviadas.at(-1);
  };

  beforeEach(() => {
    localStorage.clear();
    enviadas.length = 0;
    modo.value = REPLY_EDITOR_MODES.REPLY;
  });

  it('em grupo, o código vai ao lado do texto, e a próxima mensagem começa limpa', async () => {
    const tela = montar();
    const primeira = await enviar(tela, '@Ana Souza pode ver?');
    expect(primeira.message).toBe('@Ana Souza pode ver?');
    expect(primeira.contentAttributes).toEqual({
      whatsapp_mentions: [{ id: '1@lid', text: '@Ana Souza' }],
    });

    tela.vm.message = '@Ana Souza de novo';
    await nextTick();
    tela.vm.confirmOnSendReply();
    expect(enviadas).toHaveLength(2);
    expect(enviadas[1].contentAttributes).toBeUndefined();
  });

  it('a citação vai junto com a marcação', async () => {
    LocalStorage.updateJsonStore(LOCAL_STORAGE_KEYS.MESSAGE_REPLY_TO, 1, 9);
    const tela = montar({
      chat: { messages: [{ id: 9, content: 'Chegou?' }] },
    });
    emitter.emit(BUS_EVENTS.TOGGLE_REPLY_TO_MESSAGE);
    await nextTick();

    expect((await enviar(tela, '@Ana Souza chegou')).contentAttributes).toEqual(
      {
        in_reply_to: 9,
        whatsapp_mentions: [{ id: '1@lid', text: '@Ana Souza' }],
      }
    );
  });

  const anexo = (nome, extras) => ({
    resource: { file: new File(['x'], nome) },
    isVoiceMessage: false,
    ...extras,
  });

  it('com anexos, sai uma mensagem só, com a marcação na legenda', async () => {
    const tela = montar();
    tela.vm.attachedFiles = [anexo('a.png'), anexo('b.pdf')];
    const { files, contentAttributes } = await enviar(tela, '@Ana Souza veja');

    expect(enviadas).toHaveLength(1);
    expect(files.map(({ name }) => name)).toEqual(['a.png', 'b.pdf']);
    expect(contentAttributes.whatsapp_mentions).toHaveLength(1);
  });

  it('o anexo que só acabou de subir depois do envio sai como antes, sem marcar ninguém', async () => {
    const tela = montar();
    await enviar(tela, '@Ana Souza veja');
    tela.vm.attachedFiles = [anexo('a.png')];
    await nextTick();
    tela.vm.confirmOnSendReply();

    expect(enviadas[1].files).toHaveLength(1);
    expect(enviadas[1]).not.toHaveProperty('contentAttributes');
  });

  it('o áudio sai como antes', async () => {
    const tela = montar();
    tela.vm.attachedFiles = [anexo('voz.ogg', { isVoiceMessage: true })];
    const audio = await enviar(tela, '');

    expect(audio.files).toHaveLength(1);
    expect(audio).not.toHaveProperty('contentAttributes');
  });

  it('sem ninguém marcado no texto, a mensagem sai como antes', async () => {
    expect(await enviar(montar(), 'oi')).not.toHaveProperty(
      'contentAttributes'
    );
  });

  it.each([
    ['conversa comum', { chat: { whatsapp_api_group: false } }],
    [
      'caixa híbrida',
      {
        inbox: { channel_type: 'Channel::Whatsapp', waha_provider: undefined },
      },
    ],
    ['caixa API que não é do WAHA', { inbox: { waha_provider: false } }],
    ['conta sem a flag', { flag: false }],
  ])('%s: nada muda', async (_, opcoes) => {
    const tela = montar(opcoes);
    expect(tela.vm.grupoParaMarcar).toBeNull();
    expect(await enviar(tela, '@Ana Souza oi')).not.toHaveProperty(
      'contentAttributes'
    );
  });

  it('a nota privada não leva código nem apaga quem foi marcado na resposta', async () => {
    const tela = montar();
    tela.vm.setReplyMode(REPLY_EDITOR_MODES.NOTE);
    await nextTick();
    const nota = await enviar(tela, '@Ana Souza oi');

    expect(nota).toMatchObject({ private: true });
    expect(nota).not.toHaveProperty('contentAttributes');
    expect(tela.vm.grupoParaMarcar.rotulos()).toEqual(['@Ana Souza']);
  });

  it('a lista não abriu: avisa, e a mensagem sai sem esperar', async () => {
    vi.spyOn(PessoasDoGrupoAPI, 'daConversa').mockRejectedValue(
      new Error('503')
    );
    const tela = montar({ chat: { id: 50 } });
    await tela.vm.grupoParaMarcar.carregar();
    tela.vm.message = 'oi @ana';
    await nextTick();
    const aviso = () => tela.findComponent(AvisoSemPessoas).exists();
    expect(aviso()).toBe(true);
    tela.vm.setReplyMode(REPLY_EDITOR_MODES.NOTE);
    await nextTick();
    expect(aviso()).toBe(false);
    tela.vm.setReplyMode(REPLY_EDITOR_MODES.REPLY);
    await flushPromises();
    tela.vm.message = 'oi @ana';
    await nextTick();

    tela.vm.confirmOnSendReply();
    expect(enviadas.at(-1)).toMatchObject({ message: 'oi @ana' });
    await nextTick();
    expect(aviso()).toBe(false);
  });
});

describe('o balão', () => {
  const balao = contentAttributes => {
    contexto.valor = {
      variant: ref(MESSAGE_VARIANTS.AGENT),
      contentAttributes: ref(contentAttributes),
    };
    return mount(
      defineComponent(
        () => () => h(FormattedContent, { content: 'oi **@Ana** e @Ana Souza' })
      ),
      {
        global: {
          plugins: [VueDOMPurifyHTML, createStore({ getters: {} })],
        },
      }
    );
  };

  it('pinta só quem foi marcado', () => {
    const azuis = balao({
      whatsappMentions: [{ id: '1@lid', text: '@Ana Souza' }],
    }).findAll('.text-n-blue-11');

    expect(azuis.map(nome => nome.text())).toEqual(['@Ana Souza']);
  });

  it('sem marcação, fica como antes', () => {
    [{}, undefined].forEach(atributos =>
      expect(balao(atributos).html()).not.toContain('text-n-blue-11')
    );
  });
});
