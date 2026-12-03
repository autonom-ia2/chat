import { mount } from '@vue/test-utils';
import AttachmentsPreview from './AttachmentsPreview.vue';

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

describe('AttachmentsPreview', () => {
  it('mostra cada anexo, menos o áudio gravado, com nome e tamanho', () => {
    const previa = mount(AttachmentsPreview, { props: { attachments: TODOS } });
    expect(previa.text()).toContain('image.png');
    expect(previa.text()).toContain('contrato.pdf');
    expect(previa.text()).toContain('2 KB');
    expect(previa.text()).not.toContain('audio.ogg');
    expect(previa.findAll('button')).toHaveLength(4);
  });

  it('o x tira só aquele anexo e mantém o áudio', async () => {
    const previa = mount(AttachmentsPreview, { props: { attachments: TODOS } });
    await previa.findAll('button')[1].trigger('click');
    expect(previa.emitted('removeAttachment')).toEqual([
      [[PRINT, FIGURINHA, PDF, AUDIO]],
    ]);
  });
});
