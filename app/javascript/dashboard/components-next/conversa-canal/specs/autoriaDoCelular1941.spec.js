/* eslint-disable vue/one-component-per-file */
// #1941, item 3: na citação, no áudio e na busca, a mensagem mandada pelo celular numa caixa
// WAHA mostra quem atendia na hora (c2y_phone_author_id), nunca o remetente técnico. Com a chave
// `eco_do_whatsapp_sem_autor` (#4025), o eco de qualquer caixa de WhatsApp mostra a origem.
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

let ecoSemAutor = false;
const ligarAChave = () => {
  beforeEach(() => {
    ecoSemAutor = true;
  });
  afterEach(() => {
    ecoSemAutor = false;
  });
};

const global = () => ({
  plugins: [
    createStore({
      getters: {
        getCurrentAccountId: () => 1,
        'inboxes/getInbox': () => id => CAIXAS[id] || {},
        'agents/getAgentById': () => id => (id === JOANA.id ? JOANA : {}),
        'accounts/isFeatureEnabledonAccount': () => (_conta, chave) =>
          chave === 'eco_do_whatsapp_sem_autor' && ecoSemAutor,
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
  const solta = () =>
    mount(CitacaoDoWhatsapp, {
      props: {
        solta: { daEmpresa: true, doCelular: true, texto: 'oi' },
        inboxId: WAHA,
      },
      global: global(),
    }).find('.font-medium');

  it('chave desligada: quem atendia na hora', () => {
    expect(nome(eco(JOANA.id)).text()).toBe('Joana Reis');
    const doServidor = { external_echo: true, c2y_phone_author_id: JOANA.id };
    expect(nome(doServidor).text()).toBe('Joana Reis');
  });

  it('chave desligada, sem ninguém atribuído, agente que saiu ou mensagem antiga: "Você"', () => {
    [eco(null), eco(777), { externalEcho: true }].forEach(atributos => {
      expect(nome(atributos).text()).toBe('You');
    });
    expect(solta().text()).toBe('You');
  });

  it('chave desligada, mensagem do painel e caixa oficial: o remetente, como antes', () => {
    expect(nome({}).text()).toBe('Dono da Chave');
    expect(nome(eco(JOANA.id), OFICIAL).text()).toBe('Dono da Chave');
  });

  describe('chave ligada (#4025)', () => {
    ligarAChave();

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
      expect(solta().text()).toBe('Sent via WhatsApp');
    });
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

  it('chave desligada: a foto e o nome de quem atendia na hora', () => {
    expect(rosto(eco(JOANA.id))).toMatchObject({
      name: 'Joana Reis',
      src: JOANA.thumbnail,
    });
    const neutro = rosto(eco(null));
    expect(neutro).toMatchObject({ name: '', src: '' });
    expect(neutro.iconName).toContain('whatsapp');
  });

  it('chave desligada, gravado no painel e caixa oficial: o remetente, como antes', () => {
    const doRemetente = { name: DONO.name, src: DONO.thumbnail };
    expect(rosto({})).toMatchObject(doRemetente);
    expect(rosto(eco(JOANA.id), OFICIAL)).toMatchObject(doRemetente);
  });

  describe('chave ligada (#4025)', () => {
    ligarAChave();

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
      expect(rosto(eco(JOANA.id), OFICIAL)).toMatchObject({
        name: '',
        src: '',
      });
      expect(rosto(eco(JOANA.id), INSTAGRAM)).toMatchObject(doRemetente);
    });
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

  it('chave desligada: quem atendia na hora; sem ninguém, a equipe', () => {
    expect(autor({ contentAttributes: eco(JOANA.id) })).toBe('Joana Reis');
    expect(autor({ contentAttributes: eco(null) })).toBe('Team');
    expect(autor({ contentAttributes: eco(JOANA.id), inboxId: OFICIAL })).toBe(
      'Dono da Chave'
    );
  });

  describe('chave ligada (#4025)', () => {
    ligarAChave();

    it('a origem, com ou sem responsável', () => {
      expect(autor({ contentAttributes: eco(JOANA.id) })).toBe(
        'Sent via WhatsApp'
      );
      expect(autor({ contentAttributes: eco(null) })).toBe('Sent via WhatsApp');
    });

    it('as outras mensagens: o remetente, ou o robô sem remetente', () => {
      expect(autor({})).toBe('Dono da Chave');
      expect(
        autor({ contentAttributes: eco(JOANA.id), inboxId: OFICIAL })
      ).toBe('Sent via WhatsApp');
      expect(
        autor({ contentAttributes: eco(JOANA.id), inboxId: INSTAGRAM })
      ).toBe('Dono da Chave');
      expect(autor({ sender: null })).toBe('Bot');
    });
  });
});
