import { computed, defineComponent, h } from 'vue';
import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import MessageList from '../MessageList.vue';
import { PELES, fornecerFuso, fornecerPele } from '../../conversa-canal/pele';
import { montagem } from './montarMensagem';

// #4257: mensagem nova, ✓✓ ou contato atualizado refazem a lista inteira. O áudio que
// está tocando não pode ganhar outro endereço, senão o navegador volta ao começo.
withFullI18n('pt_BR');

vi.mock('vue-router', () => ({ useRoute: () => ({ query: {}, params: {} }) }));

const AGORA = 1798488000;

const mensagem = (id, extras = {}) => ({
  id,
  content: null,
  inbox_id: 3,
  conversation_id: 7,
  message_type: 0,
  content_type: 'text',
  status: 'sent',
  private: false,
  created_at: AGORA + id,
  sender: { id: 9, name: 'Cliente', type: 'contact' },
  content_attributes: {},
  attachments: [],
  ...extras,
});

const comAudio = (extras = {}) =>
  mensagem(41, {
    attachments: [
      {
        id: 5,
        message_id: 41,
        file_type: 'audio',
        data_url: 'https://x.test/rails/active_storage/voz.ogg',
      },
    ],
    ...extras,
  });

const montarLista = (messages, pele) =>
  mount(
    defineComponent({
      props: { messages: { type: Array, required: true } },
      setup(props) {
        fornecerPele(computed(() => pele));
        fornecerFuso(computed(() => 'America/Sao_Paulo'));
        return () =>
          h(MessageList, { currentUserId: 1, messages: props.messages });
      },
    }),
    { props: { messages }, global: montagem }
  );

describe.each([
  ['com a pele do WhatsApp', PELES.WHATSAPP],
  ['sem a pele', null],
])('áudio tocando quando a lista é refeita, %s', (_nome, pele) => {
  let relogio;
  beforeEach(() => {
    relogio = vi.spyOn(Date, 'now').mockReturnValue(1000);
  });
  afterEach(() => relogio.mockRestore());

  it.each([
    ['recebido', 0],
    ['enviado', 1],
  ])('%s: o endereço continua o mesmo', async (_lado, tipo) => {
    const wrapper = montarLista([comAudio({ message_type: tipo })], pele);
    const player = wrapper.get('audio').element;
    const endereco = player.currentSrc || player.src;
    expect(endereco).toBe('https://x.test/rails/active_storage/voz.ogg?t=1000');

    relogio.mockReturnValue(9000);
    await wrapper.setProps({
      messages: [
        comAudio({ message_type: tipo, status: 'read' }),
        mensagem(42, { content: 'Chegou outra' }),
      ],
    });

    expect(wrapper.get('audio').element).toBe(player);
    expect(player.src).toBe(endereco);
  });
});
