import { describe, it, expect, vi, beforeEach } from 'vitest';
import { mount } from '@vue/test-utils';
import TravaDaSuspensao from './TravaDaSuspensao.vue';
import { usePlanoDaCotacao } from './usePlanoDaCotacao';

// #3719 PR 3c — com a Cotação suspensa, o corpo da aba fica à vista e o que grava fica desligado, com o porquê.
vi.mock('dashboard/api/autonomiaInsurance', () => ({ default: {} }));

const montar = (props = {}) =>
  mount(TravaDaSuspensao, {
    props,
    slots: {
      default:
        '<p data-ler>Lido</p><p data-dica-da-acao>Toque em Criar</p><button data-criar>Criar</button>',
    },
  });

describe('TravaDaSuspensao', () => {
  const estado = usePlanoDaCotacao();
  beforeEach(() => estado.marcarBloqueada(false));

  it('fora da suspensão, o corpo da aba como sempre', () => {
    const wrapper = montar();
    expect(wrapper.find('[data-trava-da-suspensao]').exists()).toBe(false);
    expect(wrapper.find('fieldset').exists()).toBe(false);
  });

  it('suspensa: o cadeado com a frase; os botões e as dicas deles somem, o resto fica para ler', () => {
    estado.marcarBloqueada(true);
    const wrapper = montar();
    expect(wrapper.get('[data-trava-da-suspensao]').text()).toContain(
      'INSURANCE.PLANO.SUSPENSA.TRAVA'
    );
    const fieldset = wrapper.get('fieldset');
    expect(fieldset.attributes()).toHaveProperty('disabled');
    expect(fieldset.classes()).toEqual(
      expect.arrayContaining([
        '[&_button]:hidden',
        '[&_[data-dica-da-acao]]:hidden',
      ])
    );
    expect(wrapper.find('fieldset [data-ler]').exists()).toBe(true);
    // Fora da trava: é por onde a página relê.
    expect(wrapper.find('[data-atualizar-pagina]').exists()).toBe(true);
    expect(wrapper.find('fieldset [data-atualizar-pagina]').exists()).toBe(
      false
    );
  });

  it('suspensa e sem nada para ler na aba: uma linha com o que vem depois, sem o corpo', () => {
    estado.marcarBloqueada(true);
    const wrapper = montar({ vazia: 'AMBOS' });
    expect(wrapper.get('[data-trava-da-suspensao]').text()).toContain(
      'INSURANCE.PLANO.SUSPENSA.DEPOIS.AMBOS'
    );
    expect(wrapper.find('fieldset').exists()).toBe(false);
    expect(wrapper.find('[data-ler]').exists()).toBe(false);
    expect(wrapper.find('[data-atualizar-pagina]').exists()).toBe(true);
  });
});
