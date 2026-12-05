/* eslint-disable vue/one-component-per-file */
// #3329: na mensagem de grupo, o conector do WAHA grava o nome de quem falou com o código dele
// ("Ana (…@lid)"). A tela mostra só o nome, em todo lugar onde o texto aparece.
import { computed, defineComponent, h } from 'vue';
import { mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { createI18n } from 'vue-i18n';
import ptBR from 'dashboard/i18n/locale/pt_BR/conversaCanal.json';
import lista from 'dashboard/i18n/locale/pt_BR/listaDeConversas.json';
import PreviaDaLista from 'dashboard/components/widgets/conversation/MessagePreview.vue';
import PreviaDoCard from 'dashboard/components-next/Conversation/ConversationCard/MessagePreview.vue';
import ItemDaMensagem from 'dashboard/components-next/Conversation/ListaDeConversas/busca/ItemDaMensagem.vue';
import ResultadoDaBusca from 'dashboard/modules/search/components/MessageContent.vue';
import SearchAPI from 'dashboard/api/search';
import { useSearchCommands } from 'dashboard/modules/command-bar/composables/useSearchCommands';
import Message from '../../message/Message.vue';
import MessageMeta from '../../message/MessageMeta.vue';
import MessageActionDialogs from '../../message/actions/MessageActionDialogs.vue';
import { MESSAGE_STATUS, MESSAGE_TYPES } from '../../message/constants';
import {
  AGORA,
  gettersDaMontagem,
  montagem,
} from '../../message/specs/montarMensagem';
import { PELES, fornecerFuso, fornecerPele } from '../pele';
import CitacaoNaResposta from '../CitacaoNaResposta.vue';
import AlbumDoWhatsapp from '../album/AlbumDoWhatsapp.vue';
import { useAlbunsDaConversa } from '../album/useAlbuns';
import { semCodigoNoGrupo } from '../nomeNoGrupo';

vi.mock('vue-router', () => ({
  useRoute: () => ({ query: {}, params: {} }),
  useRouter: () => ({ push: vi.fn() }),
}));
vi.mock('dashboard/api/search', () => ({
  default: { conversations: vi.fn() },
}));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({
    checkPermissions: () => true,
    isFeatureFlagEnabled: () => true,
  }),
}));
vi.mock('dashboard/composables/useFichaDoContato', () => ({
  useFichaDoContato: () => ({}),
}));

const { INCOMING, OUTGOING } = MESSAGE_TYPES;
const WAHA = 31;
const OFICIAL = 32;
const HIBRIDA = 33;
const API = 34;
const CAIXAS = {
  [WAHA]: { id: WAHA, channel_type: 'Channel::Api', waha_provider: true },
  [OFICIAL]: { id: OFICIAL, channel_type: 'Channel::Whatsapp' },
  [HIBRIDA]: {
    id: HIBRIDA,
    channel_type: 'Channel::Whatsapp',
    waha_provider: true,
  },
  [API]: { id: API, channel_type: 'Channel::Api' },
};
const LID = '123456789012345@lid';
const GRAVADO = `👥 *Ana Souza (${LID})*\n\nBom dia`;

describe('a linha que o conector escreve', () => {
  const ler = texto => semCodigoNoGrupo(texto, 'Participante do grupo');

  // [o que o conector gravou entre os asteriscos, o que a tela mostra]
  it.each([
    [`Ana Souza (${LID})`, 'Ana Souza'],
    ['Ana Souza (5511912345678@c.us)', 'Ana Souza'],
    [`Ana (Loja) (${LID})`, 'Ana (Loja)'],
    [`Ana @ Loja (${LID})`, 'Ana @ Loja'],
    [`🌻 (${LID})`, '🌻'],
    ['5511912345678@c.us', '+55 11 91234-5678'],
    // O celular que o WhatsApp guarda sem o nono dígito.
    ['553188887777@c.us', '+55 31 8888-7777'],
    ['14155552671@c.us', '+1 415 555 2671'],
    ['5511912345678 (5511912345678@c.us)', '+55 11 91234-5678'],
    ['+55 11 91234-5678 (5511912345678@c.us)', '+55 11 91234-5678'],
    ['Loja 5511912345678 (5511912345678@c.us)', 'Loja 5511912345678'],
    // Nome só com letras que não aparecem.
    ['\u3164\u200e (5511912345678@c.us)', '+55 11 91234-5678'],
    [`\u2800 (${LID})`, 'Participante do grupo'],
    [LID, 'Participante do grupo'],
    [`   (${LID})`, 'Participante do grupo'],
    [`123456789012345 (${LID})`, 'Participante do grupo'],
    // O conector põe @c.us em todo servidor que não conhece: o número não é de telefone.
    ['123@c.us', 'Participante do grupo'],
  ])('%j vira %j', (gravado, esperado) => {
    expect(ler(`👥 *${gravado}*\n\nOi`)).toBe(`👥 *${esperado}*\n\nOi`);
    // Áudio ou foto sem legenda: só a linha, sem texto depois.
    expect(ler(`👥 *${gravado}*`)).toBe(`👥 *${esperado}*`);
  });

  it('onde o texto aparece sem formatação, sem os asteriscos do conector', () => {
    const puro = texto => semCodigoNoGrupo(texto, 'X', { textoPuro: true });
    expect(puro(`👥 *Ana (${LID})*\n\n*Oi*`)).toBe('👥 Ana\n\n*Oi*');
    expect(puro('👥 *Equipe*\n\nOi')).toBe('👥 *Equipe*\n\nOi');
  });

  it('o que a pessoa escreveu embaixo não muda, mesmo igual à linha', () => {
    const texto = `Fale com Bia (${LID})\n👥 *Bia (${LID})*\n\n a (b) @c`;
    expect(ler(`👥 *Ana (${LID})*\n\n${texto}`)).toBe(`👥 *Ana*\n\n${texto}`);
  });

  it.each([
    ['sem a linha', `Ana (${LID})`],
    ['a linha noutro lugar', `Oi\n👥 *Ana (${LID})*`],
    // Digitado no celular com *negrito*: o conector grava com dois asteriscos.
    ['digitado pela pessoa', `👥 **Ana (${LID})**`],
    ['só o código, digitado pela pessoa', `👥 **${LID}**`],
    ['sem código', '👥 *Equipe de vendas*'],
    ['parênteses que não são código', '👥 *Ana (Loja Centro)*\n\nOi'],
    ['e-mail no lugar do código', '👥 *Ana (ana@exemplo.com)*\n\nOi'],
    ['código com letras', '👥 *Ana (abc123@lid)*\n\nOi'],
    ['texto depois do código', `👥 *Ana (${LID}) oi*`],
    ['sem fechar o asterisco', `👥 *Ana (${LID})\n\nOi*`],
    ['vazio', ''],
  ])('não muda: %s', (_, texto) => {
    expect(ler(texto)).toBe(texto);
  });

  it('mensagem sem texto', () => {
    expect(ler(null)).toBe(null);
    expect(ler(undefined)).toBe(undefined);
  });
});

describe('na tela', () => {
  const conversas = [];
  let aberta = {};
  const global = (stubs = {}) => ({
    ...montagem,
    plugins: [
      createStore({
        getters: {
          ...gettersDaMontagem,
          'inboxes/getInbox': () => id => CAIXAS[id] || {},
          'inboxes/getInboxes': () => Object.values(CAIXAS),
          'agents/getAgentById': () => () => ({}),
          getAllConversations: () => conversas,
          getSelectedChat: () => aberta,
        },
      }),
      createI18n({
        legacy: false,
        locale: 'pt_BR',
        messages: { pt_BR: { ...ptBR, ...lista } },
        missingWarn: false,
        fallbackWarn: false,
      }),
    ],
    directives: { ...montagem.directives, tooltip: () => {} },
    stubs: { ...montagem.stubs, NovaConversaEntrada: true, ...stubs },
  });

  const balao = (props = {}, { pele = PELES.WHATSAPP, stubs } = {}) =>
    mount(
      defineComponent({
        setup() {
          fornecerPele(computed(() => pele));
          fornecerFuso(computed(() => 'America/Sao_Paulo'));
          return () =>
            h(Message, {
              id: 1,
              messageType: INCOMING,
              status: MESSAGE_STATUS.SENT,
              content: GRAVADO,
              conversationId: 7,
              inboxId: WAHA,
              createdAt: AGORA,
              currentUserId: 1,
              sender: { id: 2, name: 'Grupo da Loja', type: 'contact' },
              ...props,
            });
        },
      }),
      { global: global(stubs) }
    );

  const soONome = texto => {
    expect(texto).toContain('Ana Souza');
    expect(texto).not.toContain('@');
    expect(texto).not.toContain('(');
  };

  it.each([
    ['com a cara do WhatsApp', PELES.WHATSAPP],
    ['sem ela', null],
  ])('no balão, %s', (_, pele) => {
    const texto = balao({}, { pele }).text();
    soONome(texto);
    expect(texto).toContain('Bom dia');
  });

  it('no balão, quem não tem nome aparece como participante do grupo', () => {
    const texto = balao({ content: `👥 *${LID}*\n\nOi` }).text();
    expect(texto).toContain('Participante do grupo');
    expect(texto).not.toContain('@');
  });

  it('no balão traduzido', () => {
    const traduzido = `👥 *Ana Souza (${LID})*\n\nGood morning`;
    const texto = balao({
      contentAttributes: { translations: { en: traduzido } },
    }).text();
    soONome(texto);
    expect(texto).toContain('Good morning');
  });

  it('o menu da mensagem copia o que a tela mostra', () => {
    const menu = balao().findComponent({ name: 'ContextMenu' });
    expect(menu.props('message').content).toBe('👥 *Ana Souza*\n\nBom dia');
  });

  it.each([
    ['oficial', { inboxId: OFICIAL }],
    ['híbrida', { inboxId: HIBRIDA }],
    ['API sem WAHA', { inboxId: API }],
    ['nota da equipe', { private: true }],
    [
      'escrita pela equipe',
      { messageType: OUTGOING, sender: { id: 1, name: 'Bia', type: 'user' } },
    ],
  ])('não muda: %s', (_, props) => {
    expect(balao(props).text()).toContain(`Ana Souza (${LID})`);
  });

  // O conector grava como nota o aviso da mensagem que ele não conseguiu trazer.
  const NOTAS_DO_CONECTOR = ['⚠️ **Aviso**', '🖼️⚠️ **Aviso**'].map(
    aviso => `👥 *Ana Souza (${LID})*\n\n${aviso}\nAbra no celular.`
  );

  it.each(NOTAS_DO_CONECTOR)('no aviso do conector: %j', content => {
    const texto = balao({
      content,
      messageType: OUTGOING,
      private: true,
      sender: { id: 1, name: 'Conector', type: 'user' },
    }).text();
    soONome(texto);
    expect(texto).toContain('Abra no celular.');
  });

  it('nota da equipe que fala do aviso do conector não muda', () => {
    const nota = `👥 *Ana Souza (${LID})*\n\nVeja: ⚠️ **Aviso**`;
    expect(
      balao({ content: nota, messageType: OUTGOING, private: true }).text()
    ).toContain(LID);
  });

  it('na conversa individual, o texto da pessoa não muda', () => {
    const content = `Fale com Ana Souza (${LID}) ou ana@exemplo.com`;
    expect(balao({ content }).text()).toContain(content);
  });

  describe('nas versões de uma mensagem editada', () => {
    const contentAttributes = {
      editedAt: '2026-12-03T12:00:00Z',
      editHistory: [{ content: GRAVADO, editedAt: '2026-12-03T12:00:00Z' }],
    };

    it('com a cara do WhatsApp', async () => {
      const wrapper = balao(
        { content: 'Boa tarde', contentAttributes },
        { stubs: { MessageMeta } }
      );
      await wrapper.find('[data-rotulo-editada]').trigger('click');
      soONome(wrapper.find('[data-versao-anterior]').text());
      expect(wrapper.find('[data-versao-anterior]').text()).not.toContain('*');
    });

    it('sem ela', () => {
      const wrapper = balao(
        { content: 'Boa tarde', contentAttributes },
        { pele: null }
      );
      soONome(wrapper.find('[data-edit-history]').text());
    });
  });

  describe('na citação', () => {
    const citada = {
      id: 5,
      content: GRAVADO,
      messageType: INCOMING,
      inboxId: WAHA,
      sender: { name: 'Grupo da Loja', type: 'contact' },
    };

    it.each([
      ['com a cara do WhatsApp', PELES.WHATSAPP],
      ['sem ela', null],
    ])('dentro do balão, %s', (_, pele) => {
      soONome(
        balao(
          { content: 'ok', messageType: OUTGOING, inReplyTo: citada },
          { pele }
        ).text()
      );
    });

    it('em cima da caixa de resposta', () => {
      const message = {
        id: 5,
        content: GRAVADO,
        message_type: INCOMING,
        inbox_id: WAHA,
        sender: { name: 'Grupo da Loja' },
      };
      soONome(
        mount(CitacaoNaResposta, {
          props: { message },
          global: global(),
        }).text()
      );
    });

    it('de mensagem que está noutra conversa', () => {
      const solta = quotedMessage =>
        balao({ content: 'ok', contentAttributes: { quotedMessage } }).text();
      const achada = { messageId: 3, conversationId: 4, content: GRAVADO };
      soONome(solta({ ...achada, senderType: 'Contact' }));
      expect(solta({ ...achada, senderType: 'User' })).toContain(LID);
      // Trecho que só o aparelho do cliente mandou: fica como veio.
      const naoConferida = { messageId: null, unverified: true };
      expect(solta({ ...naoConferida, content: GRAVADO })).toContain(LID);
    });
  });

  const album = (daSegunda = {}) => {
    const foto = (id, extras = {}) => ({
      id,
      messageType: INCOMING,
      status: MESSAGE_STATUS.SENT,
      content: GRAVADO,
      contentAttributes: {},
      conversationId: 7,
      inboxId: WAHA,
      createdAt: AGORA - 600 + id,
      currentUserId: 1,
      senderId: 2,
      senderType: 'Contact',
      attachments: [
        { id, fileType: 'image', dataUrl: `https://x.test/${id}.jpg` },
      ],
      ...extras,
    });
    const marcador = foto(0, {
      content: null,
      attachments: [],
      contentAttributes: { isUnsupported: true, unsupportedKind: 'unknown' },
    });
    const fotos = [marcador, foto(1), foto(2, daSegunda)];
    const Conversa = defineComponent({
      setup() {
        useAlbunsDaConversa(
          computed(() => fotos),
          computed(() => null)
        );
        return () => h(Message, foto(1));
      },
    });
    return mount(
      defineComponent({
        setup() {
          fornecerPele(computed(() => PELES.WHATSAPP));
          fornecerFuso(computed(() => 'America/Sao_Paulo'));
          return () => h(Conversa);
        },
      }),
      { global: global() }
    ).findComponent(AlbumDoWhatsapp);
  };

  it('na legenda do álbum', () => {
    soONome(album().find('[data-legenda-do-album]').text());
  });

  const doServidor = (extras = {}) => ({
    id: 1,
    content: GRAVADO,
    message_type: INCOMING,
    private: false,
    inbox_id: WAHA,
    attachments: [],
    ...extras,
  });

  describe.each([
    ['na prévia da lista de conversas', PreviaDaLista],
    ['na prévia dos outros cards', PreviaDoCard],
  ])('%s', (_, componente) => {
    const previa = message =>
      mount(componente, {
        props: { message },
        global: global({ FluentIcon: true, Icon: true }),
      }).text();

    it('só o nome', () => {
      soONome(previa(doServidor()));
    });

    it.each(NOTAS_DO_CONECTOR)('só o nome no aviso do conector: %j', nota => {
      soONome(
        previa(
          doServidor({ content: nota, message_type: OUTGOING, private: true })
        )
      );
    });

    it('caixa oficial e mensagem da equipe não mudam', () => {
      expect(previa(doServidor({ inbox_id: OFICIAL }))).toContain(LID);
      expect(previa(doServidor({ message_type: OUTGOING }))).toContain(LID);
    });
  });

  it('na busca da lista de conversas, com o achado destacado', () => {
    const wrapper = mount(ItemDaMensagem, {
      props: {
        mensagem: { ...doServidor(), contact_name: 'Grupo', created_at: AGORA },
        busca: 'souza',
      },
      global: global(),
    });
    soONome(wrapper.text());
    expect(wrapper.text()).not.toContain('*');
    expect(wrapper.find('mark').text()).toBe('Souza');
  });

  it.each([
    ['mensagem', { content: GRAVADO, messageType: INCOMING }],
    [
      'aviso do conector',
      { content: NOTAS_DO_CONECTOR[0], messageType: OUTGOING, private: true },
    ],
  ])('na página de busca: %s', (_, mensagem) => {
    soONome(
      mount(ResultadoDaBusca, {
        props: { message: { ...mensagem, inboxId: WAHA }, searchTerm: 'bom' },
        global: global(),
      }).text()
    );
  });

  it('na barra de comandos', async () => {
    conversas.push({
      id: 7,
      inbox_id: WAHA,
      meta: { sender: { name: 'Loja' } },
      last_non_activity_message: doServidor(),
    });
    let comandos;
    mount(
      defineComponent({
        setup() {
          comandos = useSearchCommands();
          return () => null;
        },
      }),
      { global: global() }
    );
    const [item] = comandos.searchLoadedConversations({ text: 'Loja' });
    expect(item.subtitle).toBe('👥 Ana Souza Bom dia');

    // As conversas que vêm do servidor.
    SearchAPI.conversations.mockResolvedValue({
      data: {
        payload: {
          conversations: [
            {
              id: 8,
              inbox: { id: WAHA },
              contact: { name: 'Loja' },
              message: doServidor(),
            },
          ],
        },
      },
    });
    const [achada] = await comandos.searchConversations({ text: 'Loja' });
    expect(achada.subtitle).toBe('👥 Ana Souza Bom dia');
  });

  // O servidor gravou de quem é o número (Waha::MarcacaoRecebida); o texto continua com ele.
  describe('quem foi marcado na mensagem recebida', () => {
    const NUMERO = '100000000000002';
    const MARCADA = `👥 *Ana Souza (${LID})*\n\n@${NUMERO} pode *ver*?`;
    const marcacoes = [{ id: `${NUMERO}@lid`, text: '@Bruno Lima' }];
    const contentAttributes = { whatsappMentions: marcacoes };
    const azuis = wrapper =>
      wrapper.findAll('.text-n-blue-11.font-medium').map(nome => nome.text());
    const comONome = texto => {
      expect(texto).toContain('@Bruno Lima pode');
      expect(texto).not.toContain(NUMERO);
    };

    it.each([
      ['com a cara do WhatsApp', PELES.WHATSAPP],
      ['sem ela', null],
    ])('no balão em azul, e na citação, %s', (_, pele) => {
      const wrapper = balao({ content: MARCADA, contentAttributes }, { pele });
      comONome(wrapper.text());
      expect(azuis(wrapper)).toEqual(['@Bruno Lima']);

      const inReplyTo = {
        id: 5,
        content: MARCADA,
        contentAttributes,
        messageType: INCOMING,
        inboxId: WAHA,
        sender: { name: 'Grupo da Loja', type: 'contact' },
      };
      comONome(
        balao(
          { content: 'ok', messageType: OUTGOING, inReplyTo },
          { pele }
        ).text()
      );
    });

    it('no texto traduzido e na versão anterior da editada', async () => {
      comONome(
        balao({
          content: 'oi',
          contentAttributes: {
            ...contentAttributes,
            translations: { en: MARCADA },
          },
        }).text()
      );

      const editada = balao(
        {
          content: 'Boa tarde',
          contentAttributes: {
            ...contentAttributes,
            editedAt: '2026-12-03T12:00:00Z',
            editHistory: [
              { content: MARCADA, editedAt: '2026-12-03T12:00:00Z' },
            ],
          },
        },
        { stubs: { MessageMeta } }
      );
      await editada.find('[data-rotulo-editada]').trigger('click');
      comONome(editada.find('[data-versao-anterior]').text());
    });

    it('na legenda da segunda foto do álbum, em azul', () => {
      const legendas = album({ content: MARCADA, contentAttributes }).find(
        '[data-legenda-do-album]'
      );
      comONome(legendas.element.parentElement.textContent);
      expect(legendas.element.parentElement.innerHTML).toContain(
        'text-n-blue-11 font-medium">@Bruno Lima'
      );
    });

    it('na citação em cima da resposta e na de outra conversa', () => {
      const message = {
        id: 5,
        content: MARCADA,
        content_attributes: { whatsapp_mentions: marcacoes },
        message_type: INCOMING,
        inbox_id: WAHA,
        sender: { name: 'Grupo da Loja' },
      };
      comONome(
        mount(CitacaoNaResposta, {
          props: { message },
          global: global(),
        }).text()
      );
      const quotedMessage = {
        messageId: 3,
        conversationId: 4,
        content: MARCADA,
        senderType: 'Contact',
        whatsappMentions: marcacoes,
      };
      comONome(
        balao({ content: 'ok', contentAttributes: { quotedMessage } }).text()
      );
    });

    it.each([
      ['lista de conversas', PreviaDaLista],
      ['outros cards', PreviaDoCard],
    ])('na prévia: %s', (_, componente) => {
      const message = doServidor({
        content: MARCADA,
        content_attributes: { whatsapp_mentions: marcacoes },
      });
      comONome(
        mount(componente, {
          props: { message },
          global: global({ FluentIcon: true, Icon: true }),
        }).text()
      );
    });

    // A mandada pelo celular da caixa volta do conector como nossa, sem a linha de quem falou.
    describe('na mandada pelo celular', () => {
      const content = `@${NUMERO} pode *ver*?`;
      const doCelular = { ...contentAttributes, externalEcho: true };
      const doCelularNoServidor = doServidor({
        content,
        message_type: OUTGOING,
        content_attributes: {
          external_echo: true,
          whatsapp_mentions: marcacoes,
        },
        created_at: AGORA,
      });
      const nossa = { messageType: OUTGOING, sender: { id: 1, type: 'user' } };

      it.each([
        ['com a cara do WhatsApp', PELES.WHATSAPP],
        ['sem ela', null],
      ])('no balão em azul, e na citação, %s', (_, pele) => {
        const wrapper = balao(
          { ...nossa, content, contentAttributes: doCelular },
          { pele }
        );
        comONome(wrapper.text());
        expect(azuis(wrapper)).toEqual(['@Bruno Lima']);

        const inReplyTo = {
          id: 5,
          content,
          contentAttributes: doCelular,
          messageType: OUTGOING,
          inboxId: WAHA,
        };
        comONome(balao({ content: 'ok', inReplyTo }, { pele }).text());
      });

      it('na citação em cima da resposta e na de outra conversa', () => {
        comONome(
          mount(CitacaoNaResposta, {
            props: { message: doCelularNoServidor },
            global: global(),
          }).text()
        );
        const quotedMessage = {
          messageId: 3,
          conversationId: 4,
          content,
          senderType: 'User',
          fromPhone: true,
          whatsappMentions: marcacoes,
        };
        comONome(
          balao({ content: 'ok', contentAttributes: { quotedMessage } }).text()
        );
      });

      it.each([
        ['lista de conversas', PreviaDaLista],
        ['outros cards', PreviaDoCard],
      ])('na prévia: %s', (_, componente) => {
        comONome(
          mount(componente, {
            props: { message: doCelularNoServidor },
            global: global({ FluentIcon: true, Icon: true }),
          }).text()
        );
      });

      it('no resultado da busca da lista', () => {
        comONome(
          mount(ItemDaMensagem, {
            props: { mensagem: doCelularNoServidor, busca: 'pode' },
            global: global(),
          }).text()
        );
      });

      it('editar pelo painel parte do número, e o nome não vai ao grupo', () => {
        aberta = { id: 7, whatsapp_api_message_actions: ['edit'] };
        const dialogos = balao({
          ...nossa,
          content,
          contentType: 'text',
          senderType: 'User',
          senderId: 1,
          contentAttributes: doCelular,
        }).findComponent(MessageActionDialogs);
        aberta = {};

        expect(dialogos.props('content')).toBe(content);
      });

      it.each([
        ['nota', { private: true }],
        ['oficial', { inboxId: OFICIAL }],
        ['híbrida', { inboxId: HIBRIDA }],
      ])('não muda: %s', (_, props) => {
        expect(
          balao({
            ...nossa,
            content,
            contentAttributes: doCelular,
            ...props,
          }).text()
        ).toContain(`@${NUMERO}`);
      });
    });

    it('no resultado da busca da lista', () => {
      const mensagem = doServidor({
        content: MARCADA,
        content_attributes: { whatsapp_mentions: marcacoes },
        created_at: AGORA,
      });
      comONome(
        mount(ItemDaMensagem, {
          props: { mensagem, busca: 'pode' },
          global: global(),
        }).text()
      );
    });

    it.each([
      ['sem nome gravado', {}],
      ['oficial', { inboxId: OFICIAL, contentAttributes }],
      ['híbrida', { inboxId: HIBRIDA, contentAttributes }],
      ['nota da equipe', { private: true, contentAttributes }],
      [
        'escrita pela equipe',
        {
          messageType: OUTGOING,
          contentAttributes,
          sender: { id: 1, name: 'Bia', type: 'user' },
        },
      ],
    ])('não muda: %s', (_, props) => {
      const wrapper = balao({ content: MARCADA, ...props });
      expect(wrapper.text()).toContain(`@${NUMERO}`);
      expect(azuis(wrapper)).toEqual([]);
    });
  });
});
