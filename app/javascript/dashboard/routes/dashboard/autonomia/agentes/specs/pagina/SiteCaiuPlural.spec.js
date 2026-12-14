import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import UmProblemaPorVez from '../../components/pagina/UmProblemaPorVez.vue';
import { sitesQueCairamDeNovo } from '../../utils/siteLido';

// #3675 — o cartão da página do site que não abriu de novo dizia "Bia já usa as outras 1". O plural de "já usa" segue as
// páginas lidas (com uma só, a colada), e o resto do texto, as que não abriram.
withFullI18n('pt_BR');

const pagina = n => ({
  titulo: `Página ${n}`,
  url: `https://loja.com.br/${n}`,
});
const cartao = (lidas, caiu) => {
  const [problema] = sitesQueCairamDeNovo([
    {
      id: 5,
      source_type: 'link',
      reference: 'https://loja.com.br',
      status: 'ready',
      metadata: {
        site: {
          lidas: Array.from({ length: lidas }, (_, i) => pagina(i + 1)),
          caiu: Array.from({ length: caiu }, (_, i) => pagina(i + 50)),
          desistiu: true,
        },
      },
    },
  ]);
  return mount(UmProblemaPorVez, {
    props: {
      problemas: [problema],
      nome: 'Bia',
      podeGerenciar: true,
      podeContar: true,
    },
  });
};

describe('o cartão da página que não abriu de novo', () => {
  it('with one read page, says Bia already uses the page you pasted', () => {
    const wrapper = cartao(1, 1);
    expect(wrapper.get('[data-texto]').text()).toBe(
      'Bia já usa a página que você colou. Se o que está nela importa, conte na conversa.'
    );
    wrapper.unmount();
  });

  it('with more read pages, counts them; with more pages down, the rest goes plural', () => {
    const wrapper = cartao(3, 2);
    expect(wrapper.get('[data-texto]').text()).toBe(
      'Bia já usa as outras 3. Se o que está nelas importa, conte na conversa.'
    );
    wrapper.unmount();
  });
});
