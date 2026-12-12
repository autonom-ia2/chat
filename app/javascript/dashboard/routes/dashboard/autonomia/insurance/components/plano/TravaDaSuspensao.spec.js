import { describe, it, expect, vi, beforeEach } from 'vitest';
import { mount } from '@vue/test-utils';
import TravaDaSuspensao from './TravaDaSuspensao.vue';
import { usePlanoDaCotacao } from './usePlanoDaCotacao';

// #3719 PR 3c — com a Cotação suspensa, o corpo da aba fica à vista e o que grava fica desligado, com o porquê.
vi.mock('dashboard/api/autonomiaInsurance', () => ({ default: {} }));

const montar = () =>
  mount(TravaDaSuspensao, {
    slots: { default: '<button data-criar>Criar</button>' },
  });

describe('TravaDaSuspensao', () => {
  const estado = usePlanoDaCotacao();
  beforeEach(() => estado.marcarBloqueada(false));

  it('fora da suspensão, o corpo da aba como sempre', () => {
    const wrapper = montar();
    expect(wrapper.find('[data-trava-da-suspensao]').exists()).toBe(false);
    expect(wrapper.find('fieldset').exists()).toBe(false);
  });

  it('suspensa: o cadeado com a frase, e os botões do corpo desligados', () => {
    estado.marcarBloqueada(true);
    const wrapper = montar();
    expect(wrapper.get('[data-trava-da-suspensao]').text()).toContain(
      'INSURANCE.PLANO.SUSPENSA.TRAVA'
    );
    expect(wrapper.get('fieldset').attributes()).toHaveProperty('disabled');
    expect(wrapper.find('fieldset [data-criar]').exists()).toBe(true);
    // Fora da trava: é por onde a página relê.
    expect(wrapper.find('[data-atualizar-pagina]').exists()).toBe(true);
    expect(wrapper.find('fieldset [data-atualizar-pagina]').exists()).toBe(
      false
    );
  });
});
