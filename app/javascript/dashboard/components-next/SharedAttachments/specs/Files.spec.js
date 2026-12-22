import { shallowMount } from '@vue/test-utils';
import Files from '../Files.vue';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));

const anexo = (id, file_type, nome) => ({
  id,
  file_type,
  data_url: `https://exemplo.invalid/${nome}`,
});

describe('Files', () => {
  // #4011: o story é só o link da Meta, que vence. Não entra na lista de arquivos.
  it('lista o documento e deixa o story de fora', () => {
    const wrapper = shallowMount(Files, {
      props: {
        attachments: [
          anexo(1, 'file', 'proposta.pdf'),
          anexo(2, 'story_mention', 'mencao'),
          anexo(3, 'ig_story', 'resposta'),
        ],
      },
      global: { directives: { tooltip: {} } },
    });

    expect(wrapper.findAll('li')).toHaveLength(1);
    expect(wrapper.text()).toContain('proposta.pdf');
  });
});
