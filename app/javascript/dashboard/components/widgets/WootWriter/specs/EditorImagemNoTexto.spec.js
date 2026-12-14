// #3356: a imagem colada no meio do texto (e-mail e site) sobe antes de aparecer. Se a pessoa
// troca de conversa nesse meio tempo, ela não pode entrar no texto da conversa nova.
import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import { uploadFile } from 'dashboard/helper/uploadHelper';
import Editor from '../Editor.vue';

vi.mock('dashboard/helper/uploadHelper', () => ({ uploadFile: vi.fn() }));
vi.mock('dashboard/composables/useCaptain', () => ({
  useCaptain: () => ({ captainTasksEnabled: { value: false } }),
}));
vi.mock('dashboard/composables', async importOriginal => ({
  ...(await importOriginal()),
  useTrack: vi.fn(),
  useAlert: vi.fn(),
}));

// jsdom não tem layout; o ProseMirror mede o cursor pelos retângulos do Range.
const zero = { top: 0, bottom: 0, left: 0, right: 0, width: 0, height: 0 };
Range.prototype.getClientRects = () => [zero];
Range.prototype.getBoundingClientRect = () => zero;

const store = createStore({
  getters: { getUISettings: () => ({}), 'globalConfig/get': () => ({}) },
  actions: { updateUISettings: () => {} },
});

const FOTO = new File(['foto'], 'foto.png', { type: 'image/png' });
const ENDERECO = 'https://exemplo.test/foto.png';
let wrapper;
let subiu;

const escolherImagem = () => {
  const campo = wrapper.find('input[type="file"]');
  Object.defineProperty(campo.element, 'files', { value: [FOTO] });
  return campo.trigger('change');
};
const imagens = () => wrapper.findAll(`img[src="${ENDERECO}"]`);

beforeEach(async () => {
  useAlert.mockClear();
  uploadFile.mockImplementation(
    () =>
      new Promise(resolve => {
        subiu = () => resolve({ fileUrl: ENDERECO });
      })
  );
  wrapper = mount(Editor, {
    props: {
      modelValue: 'Oi Marina',
      channelType: 'Channel::Email',
      conversationId: 1,
      editorId: 'draft-1-REPLY',
      focusOnMount: false,
    },
    global: { plugins: [store], mocks: { $t: chave => chave } },
    attachTo: document.body,
  });
  await flushPromises();
});

afterEach(() => {
  wrapper.unmount();
  document.body.innerHTML = '';
});

it('na mesma conversa, a imagem entra no texto', async () => {
  await escolherImagem();
  subiu();
  await flushPromises();
  expect(imagens()).toHaveLength(1);
  expect(useAlert).toHaveBeenCalledTimes(1);
});

it('com outra conversa aberta, não entra no texto dela nem avisa que deu certo', async () => {
  await escolherImagem();
  await wrapper.setProps({
    conversationId: 2,
    editorId: 'draft-2-REPLY',
    modelValue: 'Oi Paulo',
  });
  subiu();
  await flushPromises();
  expect(wrapper.text()).toContain('Oi Paulo');
  expect(imagens()).toHaveLength(0);
  expect(useAlert).not.toHaveBeenCalled();
});

it('colar (Shift+Cmd+V) também guarda a conversa, mesmo com a leitura demorada', async () => {
  let leu;
  vi.stubGlobal('navigator', {
    ...navigator,
    userAgent: navigator.userAgent,
    platform: navigator.platform,
    clipboard: {
      read: () =>
        new Promise(resolve => {
          leu = () =>
            resolve([{ types: ['image/png'], getType: async () => FOTO }]);
        }),
    },
  });
  wrapper.find('.ProseMirror').element.focus();
  ['Meta', 'Control'].forEach(tecla =>
    document.dispatchEvent(
      new KeyboardEvent('keydown', {
        key: 'V',
        code: 'KeyV',
        shiftKey: true,
        metaKey: tecla === 'Meta',
        ctrlKey: tecla === 'Control',
        bubbles: true,
      })
    )
  );
  await wrapper.setProps({
    conversationId: 2,
    editorId: 'draft-2-REPLY',
    modelValue: 'Oi Paulo',
  });
  leu();
  await flushPromises();
  expect(uploadFile).toHaveBeenCalled();
  subiu();
  await flushPromises();
  expect(imagens()).toHaveLength(0);
  vi.unstubAllGlobals();
});
