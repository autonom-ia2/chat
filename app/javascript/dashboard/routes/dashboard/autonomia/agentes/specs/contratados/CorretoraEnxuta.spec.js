import { mount } from '@vue/test-utils';
import DadosDaCorretoraForm from '../../components/DadosDaCorretoraForm.vue';

// #3704 (diretor de arte) — a gaveta de criar o Agente de Cotação mostra na frente só o nome do agente e o da
// corretora. O jeito de atender vira uma linha com "Mudar", a apresentação da corretora fica atrás de um botão, e os
// valores padrão vão do mesmo jeito. Uma recusa do servidor abre o bloco recusado.
const montar = (props = {}) =>
  mount(DadosDaCorretoraForm, {
    attachTo: document.body,
    props: { modo: 'contratar', enxuto: true, passo: '', ...props },
  });

describe('DadosDaCorretoraForm enxuto (#3704)', () => {
  it('keeps the behavior and the about field folded, and sends the defaults', async () => {
    const wrapper = montar({ inicial: { nomeAgente: 'Lia' } });
    expect(wrapper.find('[data-jeito-resumo]').exists()).toBe(true);
    expect(wrapper.find('[data-jeito-de-atender]').exists()).toBe(false);
    expect(wrapper.find('[data-campo="sobre_corretora"]').exists()).toBe(false);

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

  it('opens the about field and the behavior choice on demand, with focus', async () => {
    const wrapper = montar();
    await wrapper.get('[data-abrir-sobre]').trigger('click');
    await wrapper.vm.$nextTick();
    const sobre = wrapper.get('[data-campo="sobre_corretora"]');
    expect(document.activeElement).toBe(sobre.element);

    await wrapper.get('[data-mudar-jeito]').trigger('click');
    await wrapper.vm.$nextTick();
    expect(wrapper.find('[data-jeito-de-atender]').exists()).toBe(true);
    expect(wrapper.find('[data-jeito-resumo]').exists()).toBe(false);
    wrapper.unmount();
  });

  it('opens the refused block when the server refuses it', async () => {
    const wrapper = montar();
    await wrapper.setProps({
      erro: { campo: 'sobre_corretora', texto: 'Longo demais' },
    });
    expect(wrapper.find('[data-campo="sobre_corretora"]').exists()).toBe(true);
    await wrapper.setProps({
      erro: { campo: 'comportamento', texto: 'Escolha um' },
    });
    expect(wrapper.find('[data-jeito-de-atender]').exists()).toBe(true);
    wrapper.unmount();
  });

  it('shows everything open outside the compact mode', () => {
    const wrapper = montar({ enxuto: false });
    expect(wrapper.find('[data-jeito-de-atender]').exists()).toBe(true);
    expect(wrapper.find('[data-campo="sobre_corretora"]').exists()).toBe(true);
    expect(wrapper.find('[data-abrir-sobre]').exists()).toBe(false);
    wrapper.unmount();
  });
});
