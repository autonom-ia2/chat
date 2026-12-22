import { computed } from 'vue';
import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import Message from 'dashboard/components-next/message/Message.vue';
import {
  AGORA,
  montagem,
} from 'dashboard/components-next/message/specs/montarMensagem';
import {
  MESSAGE_STATUS,
  MESSAGE_TYPES,
} from 'dashboard/components-next/message/constants';

vi.mock('vue-router', () => ({ useRoute: () => ({ query: {}, params: {} }) }));
vi.mock('../useConversaDoInstagram', async original => ({
  ...(await original()),
  useInstagramDaConversa: () => ({
    ligado: computed(() => true),
    fuso: computed(() => undefined),
    contato: computed(() => ({ name: 'Ana' })),
  }),
  // A mensagem 1 vem logo depois de outra; a 2 abre o grupo.
  useSequenciaDoInstagram: () =>
    computed(
      () =>
        new Map([
          [1, { comAnterior: true, comProxima: false }],
          [2, { comAnterior: false, comProxima: false }],
        ])
    ),
}));

withFullI18n('pt_BR');

const montar = ({ id = 1, ...props } = {}) =>
  mount(Message, {
    props: {
      id,
      messageType: MESSAGE_TYPES.INCOMING,
      status: MESSAGE_STATUS.SENT,
      content: 'Ana mencionou você',
      contentAttributes: { imageType: 'story_mention' },
      attachments: [
        { id: 9, fileType: 'story_mention', dataUrl: 'https://meta.invalid/s' },
      ],
      conversationId: 7,
      inboxId: 3,
      createdAt: AGORA,
      currentUserId: 1,
      sender: { id: 2, name: 'Ana', type: 'Contact' },
      ...props,
    },
    global: montagem,
  });

const indisponivel = wrapper => wrapper.find('[data-story-indisponivel]');

// #4011: sem cópia guardada, todo story vence em cerca de 24 horas.
describe('Story na conversa do Instagram', () => {
  it('no ar: a imagem abre o story, e o link diz isso ao leitor de tela', () => {
    const wrapper = montar();

    expect(
      wrapper.find('a[aria-label="Abrir o story em outra aba"]').exists()
    ).toBe(true);
    expect(indisponivel(wrapper).exists()).toBe(false);
  });

  it('vencido: diz que não abre mais e por quê', async () => {
    const wrapper = montar();
    await wrapper.find('a img').trigger('error');
    await wrapper.find('a video').trigger('error');

    expect(wrapper.text()).toContain('Marcou você num story');
    expect(indisponivel(wrapper).text()).toContain('Este story não abre mais');
    expect(indisponivel(wrapper).text()).toContain(
      'No Instagram, o story some depois de 24\u00a0horas.'
    );
  });

  it('o rótulo se separa da mensagem de cima, só quando há uma', () => {
    const linha = wrapper => wrapper.find('.group\\/instagram').classes();

    expect(linha(montar({ id: 1 }))).toContain('mt-2');
    expect(linha(montar({ id: 2 }))).not.toContain('mt-2');
  });
});
