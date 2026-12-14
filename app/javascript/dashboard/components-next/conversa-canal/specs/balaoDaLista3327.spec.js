import { mount } from '@vue/test-utils';
import { computed, defineComponent, h } from 'vue';
import { createStore } from 'vuex';
import { createI18n } from 'vue-i18n';
import PreviaDaLista from 'dashboard/components/widgets/conversation/MessagePreview.vue';
import PreviaDoCard from 'dashboard/components-next/Conversation/ConversationCard/MessagePreview.vue';
import en from 'dashboard/i18n/locale/en/conversaCanal.json';
import { MESSAGE_TYPES } from '../../message/constants';
import Message from '../../message/Message.vue';
import {
  AGORA,
  gettersDaMontagem,
  montagem,
} from '../../message/specs/montarMensagem';
import CitacaoNaResposta from '../CitacaoNaResposta.vue';
import { PELES, fornecerPele } from '../pele';

vi.mock('vue-router', () => ({ useRoute: () => ({ query: {}, params: {} }) }));

// #3327: a lista que chegou no balão inteiro (Message.vue) e o aviso em cima do campo.
const WAHA = 31;
const TEXTO = 'Como podemos ajudar?';
const CONTENT = `${TEXTO}\n\nOptions:\n- Vendas`;
const recebidas = (text = TEXTO) => ({
  kind: 'buttons',
  text,
  sections: [{ options: [{ id: 'v', title: 'Vendas' }] }],
});
const global = {
  ...montagem,
  plugins: [
    createStore({
      getters: {
        ...gettersDaMontagem,
        'inboxes/getInbox': () => id =>
          id === WAHA
            ? { channel_type: 'Channel::Api', waha_provider: true }
            : {},
      },
    }),
    createI18n({
      legacy: false,
      locale: 'en',
      messages: { en },
      missingWarn: false,
      fallbackWarn: false,
    }),
  ],
  directives: { ...montagem.directives, tooltip: () => {} },
};

const balao = (pele, props = {}) =>
  mount(
    defineComponent({
      setup() {
        fornecerPele(computed(() => pele));
        return () =>
          h(Message, {
            id: 2,
            messageType: MESSAGE_TYPES.INCOMING,
            status: 'sent',
            content: CONTENT,
            conversationId: 7,
            createdAt: AGORA,
            currentUserId: 1,
            sender: { id: 3, name: 'Loja Aurora', type: 'Contact' },
            contentAttributes: { receivedOptions: recebidas() },
            ...props,
          });
      },
    }),
    { global }
  );

describe('o balão da lista que chegou (#3327)', () => {
  it('mostra o texto que chegou, uma vez, e as opções como botões', () => {
    const tela = balao(PELES.WHATSAPP);
    expect(tela.text()).toContain(TEXTO);
    expect(tela.text()).not.toContain('Options:');
    expect(tela.findAll('[data-opcao-recebida]')).toHaveLength(1);
  });

  it('sem texto, só com as opções, o balão aparece', () => {
    const tela = balao(PELES.WHATSAPP, {
      content: 'Options:\n- Vendas',
      contentAttributes: { receivedOptions: recebidas('') },
    });
    expect(tela.findAll('[data-opcao-recebida]')).toHaveLength(1);
  });

  it('sem a cara do WhatsApp não há botões, e as opções ficam no texto', () => {
    const tela = balao(null);
    expect(tela.findAll('[data-opcao-recebida]')).toHaveLength(0);
    expect(tela.text()).toContain('Vendas');
  });
});

describe('a citação em cima do campo (#3327)', () => {
  const citacao = atributos =>
    mount(CitacaoNaResposta, {
      props: {
        message: {
          id: 2,
          inbox_id: 1,
          content: CONTENT,
          message_type: 0,
          attachments: [],
          sender: { id: 3, name: 'Loja Aurora', type: 'contact' },
          content_attributes: atributos,
        },
      },
      global,
    });

  it('a resposta a uma lista avisa que vai como texto', () => {
    const tela = citacao({ received_options: recebidas() });
    expect(tela.find('[data-aviso-da-opcao]').text()).toContain('goes as text');
    expect(tela.text()).not.toContain('Options:');
  });

  it('a resposta às outras mensagens não tem o aviso', () => {
    expect(citacao({}).find('[data-aviso-da-opcao]').exists()).toBe(false);
  });
});

describe('a lista que chegou num grupo (#3327 com #3329)', () => {
  const NO_GRUPO = `👥 *Ana Souza (123456789012345@lid)*\n\n${TEXTO}`;
  const content = `${NO_GRUPO}\n\nOptions:\n- Vendas`;
  const message = {
    id: 2,
    inbox_id: WAHA,
    content,
    message_type: 0,
    attachments: [],
    sender: { id: 3, name: 'Grupo da Loja', type: 'contact' },
    content_attributes: { received_options: recebidas(NO_GRUPO) },
  };
  const semCodigoNemOpcoes = texto => {
    expect(texto).toContain('Ana Souza');
    expect(texto).toContain(TEXTO);
    expect(texto).not.toContain('@lid');
    expect(texto).not.toContain('Options:');
  };

  it('no balão', () => {
    const tela = balao(PELES.WHATSAPP, {
      inboxId: WAHA,
      content,
      contentAttributes: { receivedOptions: recebidas(NO_GRUPO) },
    });
    semCodigoNemOpcoes(tela.text());
    expect(tela.findAll('[data-opcao-recebida]')).toHaveLength(1);
  });

  it('na citação dentro do balão da resposta', () => {
    const tela = balao(PELES.WHATSAPP, {
      id: 9,
      inboxId: WAHA,
      messageType: MESSAGE_TYPES.OUTGOING,
      content: 'Vendas',
      contentAttributes: {},
      inReplyTo: {
        id: 2,
        inboxId: WAHA,
        content,
        messageType: MESSAGE_TYPES.INCOMING,
        sender: message.sender,
        contentAttributes: { receivedOptions: recebidas(NO_GRUPO) },
      },
    });
    semCodigoNemOpcoes(tela.text());
  });

  it.each([
    ['em cima do campo', CitacaoNaResposta],
    ['na lista de conversas', PreviaDaLista],
    ['no cartão da conversa', PreviaDoCard],
  ])('%s', (_, componente) => {
    semCodigoNemOpcoes(
      mount(componente, { props: { message }, global }).text()
    );
  });
});
