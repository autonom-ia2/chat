// Enquanto a foto não carrega, o lugar dela fica reservado pela proporção (#3366): sem isso, a legenda saía com uma letra
// por linha e a conversa mudava de altura de uma vez.
import { computed, defineComponent, h, nextTick } from 'vue';
import { mount } from '@vue/test-utils';
import Message from '../../message/Message.vue';
import { MESSAGE_STATUS, MESSAGE_TYPES } from '../../message/constants';
import { AGORA, montagem } from '../../message/specs/montarMensagem';
import { PELES, fornecerPele } from '../pele';
import { FORMATOS } from '../midia/proporcaoDaMidia';

vi.mock('vue-router', () => ({ useRoute: () => ({ query: {}, params: {} }) }));

const FOTO = { id: 9, fileType: 'image', dataUrl: 'https://x/foto.jpg' };
const EM_PE = { ...FOTO, width: 900, height: 1200 };

const montar = (pele, anexo, content = null) =>
  mount(
    defineComponent({
      setup() {
        fornecerPele(computed(() => pele));
        return () =>
          h(Message, {
            id: 1,
            messageType: MESSAGE_TYPES.INCOMING,
            status: MESSAGE_STATUS.SENT,
            content,
            conversationId: 7,
            createdAt: AGORA,
            currentUserId: 1,
            sender: { id: 3, name: 'Camila', type: 'Contact' },
            attachments: [anexo],
          });
      },
    }),
    { global: montagem }
  );

const lugar = wrapper => wrapper.find('[data-lugar-da-foto]');

describe('lugar da foto (#3366)', () => {
  const carregadas = [];
  const terminar = async acao => {
    carregadas.splice(0).forEach(imagem => imagem[acao]());
    await nextTick();
    await nextTick();
  };

  beforeEach(() => {
    vi.stubGlobal(
      'Image',
      class {
        constructor() {
          carregadas.push(this);
        }
      }
    );
  });

  afterEach(() => {
    vi.unstubAllGlobals();
    carregadas.length = 0;
  });

  it.each([
    ['com as medidas do anexo', EM_PE, FORMATOS.emPe, '0 0 900 1200'],
    ['sem medidas, deitada', FOTO, FORMATOS.deitada, '0 0 330 248'],
  ])(
    'com a pele, no tamanho da foto: %s',
    async (_, anexo, formato, proporcao) => {
      const wrapper = montar(PELES.WHATSAPP, anexo);
      expect(lugar(wrapper).classes()).toEqual(
        expect.arrayContaining(formato.split(' '))
      );
      expect(lugar(wrapper).attributes('viewBox')).toBe(proporcao);

      await terminar('onload');
      expect(lugar(wrapper).exists()).toBe(false);
      expect(wrapper.find('img[src="https://x/foto.jpg"]').exists()).toBe(true);
    }
  );

  it('sem a pele, cabe no balão como a foto', () => {
    const wrapper = montar(null, EM_PE);
    expect(lugar(wrapper).classes()).toEqual(
      expect.arrayContaining(['max-w-full', 'h-auto'])
    );
    expect(lugar(wrapper).attributes('width')).toBe('900');
  });

  it('com legenda, a foto carrega por cima do lugar e depois toma o lugar dele', async () => {
    const wrapper = montar(PELES.WHATSAPP, EM_PE, 'Segue a foto');
    const foto = wrapper.find('[data-midia-do-whatsapp] img');
    expect(lugar(wrapper).exists()).toBe(true);
    expect(foto.classes()).toContain('absolute');

    await foto.trigger('load');
    expect(lugar(wrapper).exists()).toBe(false);
    expect(foto.classes()).not.toContain('absolute');
    expect(foto.classes()).toEqual(
      expect.arrayContaining(FORMATOS.emPe.split(' '))
    );
  });

  it('com legenda, a foto que falha mostra o aviso, e não o lugar vazio', async () => {
    const wrapper = montar(PELES.WHATSAPP, EM_PE, 'Segue a foto');
    await wrapper.find('[data-midia-do-whatsapp] img').trigger('error');

    expect(lugar(wrapper).exists()).toBe(false);
    expect(wrapper.find('.i-ph-image-broken').exists()).toBe(true);
  });
});
