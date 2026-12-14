import { describe, it, expect } from 'vitest';
import { mount } from '@vue/test-utils';
import TopoDaCotacao from './TopoDaCotacao.vue';

// #3704 — o topo único da Cotação: a linha em pedaços, o selo pelo tom e o plano no lugar do destaque.
const montar = (props = {}, slots = {}) =>
  mount(TopoDaCotacao, {
    props: { contexto: 'Cotação · Aggilizador', frase: 'Frase', ...props },
    slots,
  });

describe('TopoDaCotacao', () => {
  it('mostra o contexto, a frase, a logo sem alt e a linha sem pedaço vazio', () => {
    const wrapper = montar({ linha: ['Corretora Exemplo', '', 'canal'] });

    expect(wrapper.text()).toContain('Cotação · Aggilizador');
    expect(wrapper.get('[data-titulo-da-tela]').text()).toBe('Frase');
    expect(wrapper.get('[data-logo-aggilizador]').attributes('alt')).toBe('');
    expect(wrapper.findAll('[data-topo-linha]').map(p => p.text())).toEqual([
      'Corretora Exemplo',
      'canal',
    ]);
  });

  it('o selo leva o tom; tom desconhecido vira neutro', () => {
    expect(
      montar({ selo: { texto: 'Cotando', tom: 'mal' } })
        .get('[data-topo-selo]')
        .attributes('data-tom')
    ).toBe('mal');
    expect(
      montar({ selo: { texto: 'X', tom: 'outro' } })
        .get('[data-topo-selo]')
        .attributes('data-tom')
    ).toBe('neutro');
  });

  it('carregando: esqueleto com o texto para leitor de tela', () => {
    const wrapper = montar({ carregando: 'Carregando…', linha: ['A'] });

    expect(wrapper.get('[data-topo-carregando]').text()).toBe('Carregando…');
    expect(wrapper.find('[data-topo-linha]').exists()).toBe(false);
  });

  it('com o plano preenchido, o destaque não aparece', () => {
    const so = montar({}, { destaque: '<p data-d />' });
    expect(so.find('[data-d]').exists()).toBe(true);

    const comPlano = montar(
      {},
      { destaque: '<p data-d />', plano: '<p data-p />' }
    );
    expect(comPlano.find('[data-p]').exists()).toBe(true);
    expect(comPlano.find('[data-d]').exists()).toBe(false);
  });
});
