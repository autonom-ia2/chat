/* eslint-disable vue/one-component-per-file */
// #1941, item 3: na citação, no áudio e na busca, a mensagem mandada pelo celular numa caixa
// WAHA mostra quem atendia na hora (c2y_phone_author_id), nunca o remetente técnico.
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
const CAIXAS = {
  [WAHA]: { id: WAHA, channel_type: 'Channel::Api', waha_provider: true },
  [OFICIAL]: { id: OFICIAL, channel_type: 'Channel::Whatsapp' },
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

  it('quem atendia na hora', () => {
    expect(nome(eco(JOANA.id)).text()).toBe('Joana Reis');
    // A citada vem da lista da conversa, com os atributos como o servidor manda.
    const doServidor = { external_echo: true, c2y_phone_author_id: JOANA.id };
    expect(nome(doServidor).text()).toBe('Joana Reis');
  });

  it('sem ninguém atribuído, agente que saiu ou mensagem antiga: "Você"', () => {
    [eco(null), eco(777), { externalEcho: true }].forEach(atributos => {
      expect(nome(atributos).text()).toBe('You');
    });
  });

  it('mensagem do painel e caixa oficial: o remetente, como antes', () => {
    expect(nome({}).text()).toBe('Dono da Chave');
    expect(nome(eco(JOANA.id), OFICIAL).text()).toBe('Dono da Chave');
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

  it('a foto e o nome de quem atendia na hora', () => {
    expect(rosto(eco(JOANA.id))).toMatchObject({
      name: 'Joana Reis',
      src: JOANA.thumbnail,
    });
  });

  it('sem ninguém atribuído: o ícone neutro da caixa, sem nome nem foto', () => {
    const neutro = rosto(eco(null));
    expect(neutro).toMatchObject({ name: '', src: '' });
    expect(neutro.iconName).toContain('whatsapp');
  });

  it('gravado no painel e caixa oficial: o remetente, como antes', () => {
    const doRemetente = { name: DONO.name, src: DONO.thumbnail };
    expect(rosto({})).toMatchObject(doRemetente);
    expect(rosto(eco(JOANA.id), OFICIAL)).toMatchObject(doRemetente);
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

  it('quem atendia na hora; sem ninguém, a equipe', () => {
    expect(autor({ contentAttributes: eco(JOANA.id) })).toBe('Joana Reis');
    expect(autor({ contentAttributes: eco(null) })).toBe('Team');
  });

  it('as outras mensagens: o remetente, ou o robô sem remetente', () => {
    expect(autor({})).toBe('Dono da Chave');
    expect(autor({ contentAttributes: eco(JOANA.id), inboxId: OFICIAL })).toBe(
      'Dono da Chave'
    );
    expect(autor({ sender: null })).toBe('Bot');
  });
});
