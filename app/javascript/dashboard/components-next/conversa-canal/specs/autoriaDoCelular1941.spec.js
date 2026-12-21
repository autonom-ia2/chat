/* eslint-disable vue/one-component-per-file */
// #1941, item 3: na citação, no áudio e na busca, a mensagem mandada pelo celular numa caixa
// WhatsApp mostra a origem, nunca o responsável (c2y_phone_author_id) ou o remetente técnico.
import { defineComponent, h, ref } from 'vue';
import { mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { createI18n } from 'vue-i18n';
import conversaCanal from 'dashboard/i18n/locale/en/conversaCanal.json';
import listaDeConversas from 'dashboard/i18n/locale/en/listaDeConversas.json';
import search from 'dashboard/i18n/locale/en/search.json';
import SearchResultMessagesList from 'dashboard/modules/search/components/SearchResultMessagesList.vue';
import { MESSAGE_TYPES } from '../../message/constants';
import { provideMessageContext } from '../../message/provider';
import AudioDoWhatsapp from '../audio/AudioDoWhatsapp.vue';
import CitacaoDoWhatsapp from '../CitacaoDoWhatsapp.vue';

const WAHA = 31;
const OFICIAL = 32;
const INSTAGRAM = 33;
const CAIXAS = {
  [WAHA]: { id: WAHA, channel_type: 'Channel::Api', waha_provider: true },
  [OFICIAL]: { id: OFICIAL, channel_type: 'Channel::Whatsapp' },
  [INSTAGRAM]: { id: INSTAGRAM, channel_type: 'Channel::Instagram' },
};
const JOANA = { id: 11, name: 'Joana Reis', thumbnail: 'https://x.test/j.png' };
const DONO = {
  id: 99,
  name: 'Dono da Chave',
  thumbnail: 'https://x.test/d.png',
};

const global = () => ({
  plugins: [
    createStore({
      getters: {
        getCurrentAccountId: () => 1,
        'inboxes/getInbox': () => id => CAIXAS[id] || {},
        'agents/getAgentById': () => id => (id === JOANA.id ? JOANA : {}),
      },
    }),
    createI18n({
      legacy: false,
      locale: 'en',
      messages: { en: { ...conversaCanal, ...listaDeConversas, ...search } },
      missingWarn: false,
      fallbackWarn: false,
    }),
  ],
  directives: {
    dompurifyHtml: (el, { value }) => {
      el.innerHTML = value;
    },
  },
});

const eco = autor => ({ externalEcho: true, c2yPhoneAuthorId: autor });

describe('citação', () => {
  const nome = (contentAttributes, inboxId = WAHA) =>
    mount(CitacaoDoWhatsapp, {
      props: {
        previa: '<p>oi</p>',
        mensagem: {
          messageType: MESSAGE_TYPES.OUTGOING,
          contentAttributes,
          inboxId,
          sender: DONO,
        },
      },
      global: global(),
    }).find('.font-medium');

  it('a origem, não quem atendia na hora', () => {
    expect(nome(eco(JOANA.id)).text()).toBe('Sent via WhatsApp');
    // A citada vem da lista da conversa, com os atributos como o servidor manda.
    const doServidor = { external_echo: true, c2y_phone_author_id: JOANA.id };
    expect(nome(doServidor).text()).toBe('Sent via WhatsApp');
  });

  it('sem responsável, agente que saiu ou mensagem antiga: a mesma origem', () => {
    [eco(null), eco(777), { externalEcho: true }].forEach(atributos => {
      expect(nome(atributos).text()).toBe('Sent via WhatsApp');
    });
  });

  it('painel preserva remetente; eco oficial também identifica a origem', () => {
    expect(nome({}).text()).toBe('Dono da Chave');
    expect(nome(eco(JOANA.id), OFICIAL).text()).toBe('Sent via WhatsApp');
    expect(nome(eco(JOANA.id), INSTAGRAM).text()).toBe('Dono da Chave');
  });

  it('citação de eco verificada de outra conversa também identifica a origem', () => {
    const citacao = mount(CitacaoDoWhatsapp, {
      props: {
        solta: { daEmpresa: true, doCelular: true, texto: 'oi' },
        inboxId: WAHA,
      },
      global: global(),
    });
    expect(citacao.find('.font-medium').text()).toBe('Sent via WhatsApp');
  });
});

describe('áudio', () => {
  const rosto = (atributos, inboxId = WAHA) =>
    mount(
      defineComponent({
        setup() {
          provideMessageContext({
            sender: ref(DONO),
            orientation: ref('right'),
            contentAttributes: ref(atributos),
            inboxId: ref(inboxId),
          });
          return () =>
            h(AudioDoWhatsapp, {
              attachment: { dataUrl: 'https://x.test/a.ogg' },
            });
        },
      }),
      { global: { ...global(), stubs: { Avatar: true } } }
    )
      .findComponent({ name: 'Avatar' })
      .props();

  it('não usa a foto ou o nome de quem atendia na hora', () => {
    const neutro = rosto(eco(JOANA.id));
    expect(neutro).toMatchObject({ name: '', src: '' });
    expect(neutro.iconName).toContain('whatsapp');
  });

  it('sem ninguém atribuído: o ícone neutro da caixa, sem nome nem foto', () => {
    const neutro = rosto(eco(null));
    expect(neutro).toMatchObject({ name: '', src: '' });
    expect(neutro.iconName).toContain('whatsapp');
  });

  it('gravado no painel: remetente; eco oficial: ícone da caixa', () => {
    const doRemetente = { name: DONO.name, src: DONO.thumbnail };
    expect(rosto({})).toMatchObject(doRemetente);
    expect(rosto(eco(JOANA.id), OFICIAL)).toMatchObject({ name: '', src: '' });
    expect(rosto(eco(JOANA.id), INSTAGRAM)).toMatchObject(doRemetente);
  });
});

describe('busca', () => {
  const autor = mensagem =>
    mount(SearchResultMessagesList, {
      props: {
        messages: [
          { id: 1, inboxId: WAHA, content: 'oi', sender: DONO, ...mensagem },
        ],
      },
      global: {
        ...global(),
        mocks: { $t: chave => chave },
        stubs: {
          SearchResultSection: { template: '<div><slot /></div>' },
          SearchResultMessageItem: { template: '<div><slot /></div>' },
          MessageContent: true,
        },
      },
    })
      .findComponent({ name: 'MessageContent' })
      .props('author');

  it('a origem, com ou sem responsável', () => {
    expect(autor({ contentAttributes: eco(JOANA.id) })).toBe(
      'Sent via WhatsApp'
    );
    expect(autor({ contentAttributes: eco(null) })).toBe('Sent via WhatsApp');
  });

  it('as outras mensagens: o remetente, ou o robô sem remetente', () => {
    expect(autor({})).toBe('Dono da Chave');
    expect(autor({ contentAttributes: eco(JOANA.id), inboxId: OFICIAL })).toBe(
      'Sent via WhatsApp'
    );
    expect(
      autor({ contentAttributes: eco(JOANA.id), inboxId: INSTAGRAM })
    ).toBe('Dono da Chave');
    expect(autor({ sender: null })).toBe('Bot');
  });
});
