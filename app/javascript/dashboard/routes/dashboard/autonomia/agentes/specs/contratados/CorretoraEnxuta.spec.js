import { mount } from '@vue/test-utils';
import DadosDaCorretoraForm from '../../components/DadosDaCorretoraForm.vue';

// #3704 (diretor de arte) — a gaveta de criar o Agente de Cotação mostra na frente só o nome do agente e o da
// corretora. O jeito de atender, o horário e a apresentação da corretora ficam num cartão "Já vem pronto" com um
// "Ajustar", e os valores padrão vão do mesmo jeito. Uma recusa de um deles abre os três.
const montar = (props = {}) =>
  mount(DadosDaCorretoraForm, {
    attachTo: document.body,
    props: { modo: 'contratar', enxuto: true, passo: '', ...props },
  });

const abertos = wrapper => ({
  sobre: wrapper.find('[data-campo="sobre_corretora"]').exists(),
  jeito: wrapper.find('[data-jeito-de-atender]').exists(),
  horario: wrapper.find('[data-horario-equipe]').exists(),
});

describe('DadosDaCorretoraForm enxuto (#3704)', () => {
  it('shows the ready-made card instead of the optional blocks, and sends the defaults', async () => {
    const wrapper = montar({ inicial: { nomeAgente: 'Lia' } });
    const pronto = wrapper.get('[data-ja-vem-pronto]');
    expect(pronto.text()).toContain('AGENTS.CONTRATADOS.ENXUTO.PRONTO_JEITO');
    expect(pronto.text()).toContain('AGENTS.CONTRATADOS.ENXUTO.PRONTO_HORARIO');
    expect(abertos(wrapper)).toEqual({
      sobre: false,
      jeito: false,
      horario: false,
    });

    await wrapper.get('[data-campo="nome_corretora"]').setValue('Corretora X');
    wrapper.vm.enviar();
    const [campos] = wrapper.emitted('enviar')[0];
    expect(campos).toMatchObject({
      nomeAgente: 'Lia',
      nomeCorretora: 'Corretora X',
      sobreCorretora: '',
      comportamento: 'consultivo',
    });
    expect(campos.horarioEquipe).toBeTruthy();
    wrapper.unmount();
  });

  it('Adjust opens the three blocks, with focus on the first', async () => {
    const wrapper = montar();
    await wrapper.get('[data-ajustar]').trigger('click');
    await wrapper.vm.$nextTick();
    expect(abertos(wrapper)).toEqual({
      sobre: true,
      jeito: true,
      horario: true,
    });
    expect(wrapper.find('[data-ja-vem-pronto]').exists()).toBe(false);
    expect(document.activeElement).toBe(
      wrapper.get('[data-campo="sobre_corretora"]').element
    );
    wrapper.unmount();
  });

  it.each(['sobre_corretora', 'comportamento', 'horario_equipe'])(
    'opens the blocks when the server refuses %s',
    async campo => {
      const wrapper = montar();
      await wrapper.setProps({ erro: { campo, texto: 'Recusado' } });
      expect(abertos(wrapper)).toEqual({
        sobre: true,
        jeito: true,
        horario: true,
      });
      wrapper.unmount();
    }
  );

  it('shows everything open outside the compact mode', () => {
    const wrapper = montar({ enxuto: false });
    expect(abertos(wrapper)).toEqual({
      sobre: true,
      jeito: true,
      horario: true,
    });
    expect(wrapper.find('[data-ja-vem-pronto]').exists()).toBe(false);
    wrapper.unmount();
  });
});
