import { mount } from '@vue/test-utils';
import HorarioDaEquipe from '../../components/HorarioDaEquipe.vue';
import { diasDaEquipe } from '../../utils/horarioDaEquipe';

// #3505 (diretor de arte) — os dias vão de segunda a domingo e, no contratar (`recolherNoCelular`), no celular começam
// recolhidos no resumo, com "Mudar os dias"; com erro, abertos, para o dia em vermelho aparecer. Na gaveta, abertos.
const montar = (props = {}) =>
  mount(HorarioDaEquipe, {
    props: { modelValue: diasDaEquipe(), ...props },
  });

describe('HorarioDaEquipe (#3505)', () => {
  it('lists the days from Monday to Sunday and keeps the index of each one', async () => {
    const wrapper = montar();
    const dias = wrapper.findAll('[data-dia]');
    expect(dias).toHaveLength(7);
    expect(dias[0].text()).toContain('D1');
    expect(dias[6].text()).toContain('D0');

    await wrapper
      .findAllComponents({ name: 'DiaDoHorario' })[6]
      .vm.$emit('update:modelValue', { ...diasDaEquipe()[0], ligado: true });
    const [mudado] = wrapper.emitted('update:modelValue')[0];
    expect(mudado[0]).toMatchObject({ dia: 0, ligado: true });
    expect(mudado[1]).toMatchObject({ dia: 1, ligado: true });
  });

  it('shows the days open in the team hours drawer', () => {
    const wrapper = montar();
    expect(wrapper.find('[data-horario-resumo]').exists()).toBe(false);
    expect(wrapper.find('[data-horario-mudar-dias]').exists()).toBe(false);
    expect(wrapper.get('[data-horario-dias]').classes()).toContain('flex');
  });

  it('starts with the days folded into the summary on the phone when hiring', async () => {
    const wrapper = montar({ recolherNoCelular: true });
    expect(wrapper.find('[data-horario-resumo]').text()).toContain('GRUPO');
    expect(wrapper.get('[data-horario-dias]').classes()).toContain('hidden');
    const botao = wrapper.get('[data-horario-mudar-dias]');
    expect(botao.attributes('aria-expanded')).toBe('false');

    await botao.trigger('click');
    expect(wrapper.find('[data-horario-resumo]').exists()).toBe(false);
    expect(wrapper.get('[data-horario-dias]').classes()).toContain('flex');
    expect(botao.attributes('aria-expanded')).toBe('true');
  });

  it('folds the days on every screen size in the compact create drawer (#3704)', async () => {
    const wrapper = montar({ recolherSempre: true });
    const resumo = wrapper.get('[data-horario-resumo]');
    expect(resumo.classes()).not.toContain('md:hidden');
    expect(wrapper.get('[data-horario-dias]').classes()).not.toContain(
      'md:flex'
    );
    const botao = wrapper.get('[data-horario-mudar-dias]');
    expect(botao.classes()).not.toContain('md:hidden');

    await botao.trigger('click');
    expect(wrapper.get('[data-horario-dias]').classes()).toContain('flex');
  });

  it('opens the days when there is an error', () => {
    const wrapper = montar({ recolherNoCelular: true, erro: 'Arrume o dia' });
    expect(wrapper.find('[data-horario-resumo]').exists()).toBe(false);
    expect(wrapper.find('[data-horario-mudar-dias]').exists()).toBe(false);
    expect(wrapper.get('[data-horario-dias]').classes()).toContain('flex');
  });

  it('keeps the days open after the error goes away, while the person fixes them', async () => {
    const comErro = montar({ recolherNoCelular: true, erro: 'Arrume o dia' });
    await comErro.setProps({ erro: '' });
    expect(comErro.find('[data-horario-resumo]').exists()).toBe(false);
    expect(comErro.get('[data-horario-dias]').classes()).toContain('flex');

    const recusado = montar({ recolherNoCelular: true });
    await recusado.setProps({ erro: 'Arrume o dia' });
    await recusado.setProps({ erro: '' });
    expect(recusado.get('[data-horario-dias]').classes()).toContain('flex');
  });
});
