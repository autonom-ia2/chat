import { describe, it, expect, vi } from 'vitest';
import { mount } from '@vue/test-utils';
import InsurancePage from './InsurancePage.vue';

const push = vi.fn();
vi.mock('vue-router', () => ({
  useRouter: () => ({ push }),
}));
// #3704: a flag cotacao_tela_nova (desligada por padrão) decide o desenho da aba Agente.
const flags = vi.hoisted(() => ({ ligadas: [] }));
vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  return {
    useMapGetter: nome =>
      computed(() =>
        nome === 'getCurrentAccountId'
          ? 1
          : (_conta, flag) => flags.ligadas.includes(flag)
      ),
  };
});

describe('InsurancePage', () => {
  const mountPage = tab =>
    mount(InsurancePage, {
      props: { tab },
      global: {
        stubs: {
          InsuranceConnectionsTab: {
            template: '<div data-tab="connections" />',
          },
          InsuranceAgentTab: { template: '<div data-tab="agent" />' },
          TopoDoAgente: { template: '<div data-topo-novo />' },
          CorpoDoAgente: { template: '<div data-corpo-novo />' },
        },
      },
    });

  it('renders the two tabs and marks the active one', () => {
    const wrapper = mountPage('connections');
    const tabs = wrapper.findAll('[role="tab"]');

    expect(tabs).toHaveLength(2);
    expect(tabs[0].attributes('aria-selected')).toBe('true');
    expect(tabs[1].attributes('aria-selected')).toBe('false');
    expect(wrapper.find('[data-tab="connections"]').exists()).toBe(true);
    expect(wrapper.find('[data-tab="agent"]').exists()).toBe(false);
  });

  it('shows the agent tab content when tab=agent', () => {
    const wrapper = mountPage('agent');

    expect(wrapper.find('[data-tab="agent"]').exists()).toBe(true);
    expect(wrapper.findAll('[role="tab"]')[1].attributes('aria-selected')).toBe(
      'true'
    );
  });

  it('with cotacao_tela_nova on, the agent tab gets the new top, tabs and body', async () => {
    flags.ligadas = ['cotacao_tela_nova'];
    const wrapper = mountPage('agent');

    expect(wrapper.find('[data-topo-novo]').exists()).toBe(true);
    expect(wrapper.find('[data-corpo-novo]').exists()).toBe(true);
    expect(wrapper.find('[data-tab="agent"]').exists()).toBe(false);
    const abas = wrapper.findAll('nav button');
    expect(abas[1].attributes('aria-current')).toBe('page');
    await abas[0].trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'autonomia_insurance_connections',
    });

    // A aba Conexão segue a de sempre até a #3703.
    const conexao = mountPage('connections');
    expect(conexao.find('[data-tab="connections"]').exists()).toBe(true);
    expect(conexao.find('[data-topo-novo]').exists()).toBe(false);
    flags.ligadas = [];
    push.mockClear();
  });

  it('navigates by named route when another tab is clicked, and not for the current one', async () => {
    const wrapper = mountPage('connections');
    const tabs = wrapper.findAll('[role="tab"]');

    await tabs[0].trigger('click');
    expect(push).not.toHaveBeenCalled();

    await tabs[1].trigger('click');
    expect(push).toHaveBeenCalledWith({ name: 'autonomia_insurance_agent' });
  });
});
