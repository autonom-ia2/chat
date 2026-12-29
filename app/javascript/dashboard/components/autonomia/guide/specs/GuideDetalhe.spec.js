import { mount } from '@vue/test-utils';
import GuideDetalhe from '../GuideDetalhe.vue';

const montar = descricao => mount(GuideDetalhe, { props: { descricao } });
const mensagens = [
  { titulo: 'Versão 1', texto: 'Oi, [Nome]!\nTudo bem?' },
  { titulo: 'Versão 2', texto: 'Olá!' },
];
const detalhe =
  'Canal: Vendas (SMS)\n\nMetade recebe cada uma.\n\nVersão 1:\nOi, [Nome]!\nTudo bem?\n\nVersão 2:\nOlá!';

describe('GuideDetalhe', () => {
  it('separa cada mensagem do cliente, sem repetir nem perder texto', () => {
    const wrapper = montar({ detalhe, mensagens });

    expect(wrapper.findAll('p').map(p => p.element.textContent.trim())).toEqual(
      [
        'Canal: Vendas (SMS)',
        'Metade recebe cada uma.',
        'Versão 1:',
        'Oi, [Nome]!\nTudo bem?',
        'Versão 2:',
        'Olá!',
      ]
    );
  });

  it.each([
    ['o cartão antigo', { detalhe }],
    ['a mensagem que não bate', { detalhe: `${detalhe} mais`, mensagens }],
  ])('%s mostra o texto inteiro', (_, descricao) => {
    const wrapper = montar(descricao);

    expect(wrapper.find('[data-mensagem]').exists()).toBe(false);
    expect(wrapper.get('p').element.textContent.trim()).toBe(descricao.detalhe);
  });
});
