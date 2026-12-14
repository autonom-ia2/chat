import { describe, it, expect, vi } from 'vitest';
import { flushPromises, mount } from '@vue/test-utils';
import InsurancePage from './InsurancePage.vue';

const push = vi.fn();
const replace = vi.fn();
const rota = vi.hoisted(() => ({ query: {}, params: { accountId: '1' } }));
vi.mock('vue-router', () => ({
  useRouter: () => ({ push, replace }),
  useRoute: () => rota,
}));
// #3704: a flag cotacao_tela_nova (desligada por padrão) decide o desenho da aba Agente.
const flags = vi.hoisted(() => ({ ligadas: [] }));
// #3719 PR 3c: a conta diz se a página abre, se é a oferta e se a Cotação está suspensa.
const conta = vi.hoisted(() => ({
  atual: { autonomia_insurance_pagina: true },
}));
vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  const daConta = () => conta.atual;
  return {
    useStore: () => ({ dispatch: vi.fn() }),
    useMapGetter: nome =>
      computed(() => {
        if (nome === 'getCurrentAccountId') return 1;
        if (nome === 'accounts/getAccount') return daConta;
        return (_conta, flag) => flags.ligadas.includes(flag);
      }),
  };
});
const api = vi.hoisted(() => ({ plano: vi.fn() }));
vi.mock('dashboard/api/autonomiaInsurance', () => ({ default: api }));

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
              '<div data-casca :data-aba="aba"><slot name="plano" /><slot name="faixa" /><button data-trocar @click="$emit(`trocar`, `conexao`)" /></div>',
          },
          OfertaDaCotacao: { template: '<div data-oferta />' },
          PlanoDaCotacao: {
            props: ['lugar'],
            template: '<div data-plano :data-lugar="lugar" />',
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

  // #3719 PR 3c
  it('a conta sem a página e com a oferta vê a oferta no lugar das abas, e não lê o plano', () => {
    api.plano.mockClear();
    conta.atual = { autonomia_insurance_oferta: true };
    const wrapper = mountPage('connections');
    expect(wrapper.find('[data-oferta]').exists()).toBe(true);
    expect(wrapper.find('[role="tab"]').exists()).toBe(false);
    expect(api.plano).not.toHaveBeenCalled();
    conta.atual = { autonomia_insurance_pagina: true };
  });

  it('com o plano, a faixa entra na casca; com a Cotação suspensa, o aviso vai para o topo', async () => {
    flags.ligadas = ['cotacao_tela_nova'];
    api.plano.mockResolvedValue({
      data: { payload: { situacao: 'gratis', agente_criado: true } },
    });
    const wrapper = mountPage('connections');
    await flushPromises();
    expect(api.plano).toHaveBeenCalled();
    expect(wrapper.find('[data-plano][data-lugar="faixa"]').exists()).toBe(
      true
    );
    expect(wrapper.find('[data-plano][data-lugar="topo"]').exists()).toBe(
      false
    );

    conta.atual = {
      autonomia_insurance_pagina: true,
      autonomia_insurance_bloqueada: true,
    };
    const suspensa = mountPage('connections');
    await flushPromises();
    expect(suspensa.find('[data-plano][data-lugar="topo"]').exists()).toBe(
      true
    );
    conta.atual = { autonomia_insurance_pagina: true };
    flags.ligadas = [];
  });
});
