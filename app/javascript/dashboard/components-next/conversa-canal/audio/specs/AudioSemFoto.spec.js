import { ref } from 'vue';
import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import AudioDoWhatsapp from '../AudioDoWhatsapp.vue';

// #3571: dentro do cartão da ligação o player vem sem o círculo ao lado (laranja do
// arquivo de áudio ou foto da voz); o ▶ continua.
withFullI18n('pt_BR');

vi.mock('../../../message/provider.js', () => ({
  useMessageContext: () => ({
    sender: ref({ id: 1, name: 'Marina', type: 'user' }),
    orientation: ref('right'),
    contentAttributes: ref({}),
    status: ref('sent'),
    inboxId: ref(7),
  }),
}));
vi.mock('../ondaDoAudio', async importOriginal => ({
  ...(await importOriginal()),
  carregarOnda: () => Promise.resolve(null),
}));

const montar = (meta, semFoto) =>
  mount(AudioDoWhatsapp, {
    props: {
      attachment: { id: 1, dataUrl: 'https://x.test/ligacao.ogg', meta },
      semFoto,
    },
    global: { stubs: { Avatar: true } },
  });

describe('AudioDoWhatsapp sem foto (#3571)', () => {
  it('arquivo de áudio: sem o círculo laranja, com o ▶', () => {
    const comFoto = montar({ isVoiceMessage: false }, false);
    const semFoto = montar({ isVoiceMessage: false }, true);
    expect(comFoto.find('[data-audio-arquivo]').exists()).toBe(true);
    expect(semFoto.find('[data-audio-arquivo]').exists()).toBe(false);
    expect(semFoto.find('button').exists()).toBe(true);
  });

  it('voz: sem a foto com o microfone', () => {
    expect(montar({}, false).find('avatar-stub').exists()).toBe(true);
    expect(montar({}, true).find('avatar-stub').exists()).toBe(false);
  });
});
