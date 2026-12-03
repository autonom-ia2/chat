import { mount } from '@vue/test-utils';
import { computed, defineComponent, h } from 'vue';
import { createStore } from 'vuex';
import { createI18n } from 'vue-i18n';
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
    createStore({ getters: gettersDaMontagem }),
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
