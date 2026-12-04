import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import AttachmentsPreview from './AttachmentsPreview.vue';

vi.mock(
  'dashboard/components-next/conversa-canal/marcar-imagem/JanelaDeMarcar.vue',
  () => ({
    default: {
      name: 'JanelaDeMarcar',
      props: ['src', 'nome', 'tipo', 'aoSalvar'],
      emits: ['fechar'],
      template: '<div data-janela />',
    },
  })
);

const anexo = (nome, tipo, extras = {}) => ({
  resource: { name: nome, type: tipo, size: 2048 },
  thumb: `data:${tipo};base64,AA==`,
  ...extras,
});
const PRINT = anexo('image.png', 'image/png');
const FOTO = anexo('foto.jpg', 'image/jpeg');
const FIGURINHA = anexo('figurinha.webp', 'image/webp');
const PDF = anexo('contrato.pdf', 'application/pdf');
const AUDIO = anexo('audio.ogg', 'audio/ogg', { isVoiceMessage: true });
const TODOS = [PRINT, FOTO, FIGURINHA, PDF, AUDIO];

enableAutoUnmount(afterEach);

describe('AttachmentsPreview', () => {
  it('mostra cada anexo, menos o áudio gravado, com nome e tamanho', () => {
    const previa = mount(AttachmentsPreview, { props: { attachments: TODOS } });
    expect(previa.text()).toContain('image.png');
    expect(previa.text()).toContain('contrato.pdf');
    expect(previa.text()).toContain('2 KB');
    expect(previa.text()).not.toContain('audio.ogg');
    expect(previa.findAll('button')).toHaveLength(4);
  });

  it('mostra o áudio que ficou sem o gravador aberto, e o x o tira (#3367)', async () => {
    const guardado = { ...AUDIO, semGravador: true };
    const previa = mount(AttachmentsPreview, {
      props: { attachments: [PDF, guardado] },
    });
    expect(previa.text()).toContain('audio.ogg');
    await previa.findAll('button')[1].trigger('click');
    expect(previa.emitted('removeAttachment')).toEqual([[[PDF]]]);
  });

  it('o x tira só aquele anexo e mantém o áudio', async () => {
    const previa = mount(AttachmentsPreview, { props: { attachments: TODOS } });
    await previa.findAll('button')[1].trigger('click');
    expect(previa.emitted('removeAttachment')).toEqual([
      [[PRINT, FIGURINHA, PDF, AUDIO]],
    ]);
  });

  describe('com quem sabe trocar o anexo (#3328)', () => {
    const montar = (attachments, trocarPelaMarcada = vi.fn()) =>
      mount(AttachmentsPreview, { props: { attachments, trocarPelaMarcada } });
    const abrir = async (previa, indice = 0) => {
      await previa.findAll('[data-marcar-imagem]')[indice].trigger('click');
      await flushPromises();
      return previa.findComponent({ name: 'JanelaDeMarcar' });
    };

    it('só PNG e JPEG ganham o Marcar; o x continua tirando só aquele', async () => {
      const previa = montar(TODOS);
      expect(previa.findAll('[data-marcar-imagem]')).toHaveLength(2);
      expect(previa.text()).toContain('contrato.pdf');
      await previa.findAll('[data-remover-imagem]')[1].trigger('click');
      expect(previa.emitted('removeAttachment')).toEqual([
        [[PRINT, FIGURINHA, PDF, AUDIO]],
      ]);
    });

    it('lê nome, tipo e tamanho do arquivo que subiu pelo envio direto', async () => {
      const subiu = {
        resource: {
          filename: 'subiu.png',
          content_type: 'image/png',
          byte_size: 2048,
        },
        thumb: 'data:image/png;base64,AA==',
      };
      const previa = montar([subiu]);
      expect(previa.text()).toContain('subiu.png');
      expect(previa.text()).toContain('2 KB');
      const janela = await abrir(previa);
      expect(janela.props()).toMatchObject({
        src: subiu.thumb,
        nome: 'subiu.png',
        tipo: 'image/png',
      });
    });

    it('avisa enquanto a janela está aberta e troca o anexo certo', async () => {
      const trocar = vi.fn();
      const previa = montar(TODOS, trocar);
      const janela = await abrir(previa, 1);
      expect(previa.emitted('marcando')).toEqual([[true]]);
      janela.props('aoSalvar')('arquivo marcado');
      expect(trocar).toHaveBeenCalledWith(FOTO, 'arquivo marcado');
      janela.vm.$emit('fechar');
      await flushPromises();
      expect(previa.find('[data-janela]').exists()).toBe(false);
      expect(previa.emitted('marcando')).toEqual([[true], [false]]);
    });

    it('se a prévia sai com a janela aberta, o envio é liberado', async () => {
      const previa = montar([PRINT]);
      await abrir(previa);
      await previa.setProps({ attachments: [] });
      expect(previa.emitted('marcando')).toEqual([[true], [false]]);
    });

    it('com rede lenta, tocar em duas imagens abre uma janela só', async () => {
      const previa = montar([PRINT, FOTO]);
      const [primeira, segunda] = previa.findAll('[data-marcar-imagem]');
      primeira.element.click();
      segunda.element.click();
      await vi.dynamicImportSettled();
      await flushPromises();
      expect(previa.findAll('[data-janela]')).toHaveLength(1);
      expect(previa.emitted('marcando')).toEqual([[true]]);
      previa.findComponent({ name: 'JanelaDeMarcar' }).vm.$emit('fechar');
      await flushPromises();
      await abrir(previa, 1);
      expect(previa.findAll('[data-janela]')).toHaveLength(1);
    });

    it('não abre se o anexo saiu enquanto a janela carregava', async () => {
      const previa = montar([PRINT]);
      const clique = previa.find('[data-marcar-imagem]').trigger('click');
      await previa.setProps({ attachments: [FOTO] });
      await clique;
      await flushPromises();
      expect(previa.find('[data-janela]').exists()).toBe(false);
      expect(previa.emitted('marcando')).toBeUndefined();
    });
  });
});
