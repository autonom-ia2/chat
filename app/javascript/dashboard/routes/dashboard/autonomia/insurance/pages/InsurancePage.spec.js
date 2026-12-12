import { describe, it, expect, vi } from 'vitest';
import { mount } from '@vue/test-utils';
import InsurancePage from './InsurancePage.vue';

const push = vi.fn();
const replace = vi.fn();
const rota = vi.hoisted(() => ({ query: {} }));
vi.mock('vue-router', () => ({
  useRouter: () => ({ push, replace }),
  useRoute: () => rota,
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
          CascaDaCotacao: {
            props: ['aba'],
            emits: ['trocar'],
            template:
              '<div data-casca :data-aba="aba"><button data-trocar @click="$emit(`trocar`, `conexao`)" /></div>',
          },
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

  it('with cotacao_tela_nova on, the page is the new shell, on the tab from the route or from ?aba', async () => {
    flags.ligadas = ['cotacao_tela_nova'];
    const wrapper = mountPage('agent');

    expect(wrapper.get('[data-casca]').attributes('data-aba')).toBe('agente');
    expect(wrapper.find('[role="tab"]').exists()).toBe(false);
    expect(wrapper.find('[data-tab="agent"]').exists()).toBe(false);
    await wrapper.get('[data-trocar]').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'autonomia_insurance_connections',
      query: { aba: 'conexao' },
    });

    expect(
      mountPage('connections').get('[data-casca]').attributes('data-aba')
    ).toBe('conexao');
    rota.query = { aba: 'agente' };
    expect(
      mountPage('connections').get('[data-casca]').attributes('data-aba')
    ).toBe('agente');
    rota.query = { aba: 'agente' };
    rota.name = 'autonomia_insurance_connections';
    mountPage('connections');
    expect(replace).toHaveBeenCalledWith({
      name: 'autonomia_insurance_agent',
      query: { aba: 'agente' },
    });
    // O resto do endereço vai junto: `?acao=senha` (#3703) chega à aba Conexão.
    rota.query = { aba: 'conexao', acao: 'senha' };
    rota.name = 'autonomia_insurance_agent';
    mountPage('agent');
    expect(replace).toHaveBeenCalledWith({
      name: 'autonomia_insurance_connections',
      query: { aba: 'conexao', acao: 'senha' },
    });
    rota.query = {};
    delete rota.name;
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
