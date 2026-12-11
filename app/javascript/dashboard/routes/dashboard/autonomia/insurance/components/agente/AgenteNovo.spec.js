import { describe, it, expect, vi, beforeEach } from 'vitest';
import { defineComponent, h } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import TopoDoAgente from './TopoDoAgente.vue';
import CorpoDoAgente from './CorpoDoAgente.vue';

// #3704 PR 1 — o topo e o corpo da aba Agente de Cotação no desenho novo. Os dois leem o mesmo agente
// (useAgenteDaCotacao): aqui sobem juntos, como na página.
const api = vi.hoisted(() => ({
  getQuoteAgent: vi.fn(),
  getMeasurement: vi.fn(),
}));
vi.mock('dashboard/api/autonomiaInsurance', () => ({ default: api }));

const permissoes = vi.hoisted(() => ({
  insurance_manage: true,
  autonomia_manage: true,
}));
vi.mock('dashboard/composables/useCanManage', async () => {
  const { computed } = await import('vue');
  return { useCanManage: chave => computed(() => permissoes[chave]) };
});
const useAlert = vi.hoisted(() => vi.fn());
vi.mock('dashboard/composables', () => ({ useAlert }));
vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  return { useMapGetter: () => computed(() => false) };
});

const push = vi.hoisted(() => vi.fn());
vi.mock('vue-router', () => ({
  useRouter: () => ({ push }),
  useRoute: () => ({ params: { accountId: '7' } }),
}));

const cotando = {
  id: 9,
  name: 'Lia',
  agent_type: 'insurance_quote',
  enabled: true,
  status: 'active',
  tem_onde_trabalhar: true,
  specialists: [
    { slug: 'cotacao_auto', name: 'Automóvel' },
    { slug: 'cotacao_residencial', name: 'Residencial' },
  ],
  channels: [{ id: 3, name: 'WhatsApp Vendas', channel_type: 'Channel::Api' }],
  cotacao: {
    nome_corretora: 'Corretora Exemplo',
    sobre_corretora: '',
    comportamento: 'consultivo',
  },
};

const Pagina = defineComponent({
  setup: () => () => h('div', [h(TopoDoAgente), h(CorpoDoAgente)]),
});

const montar = async () => {
  const wrapper = mount(Pagina, {
    global: {
      stubs: {
        RouterLink: {
          props: ['to'],
          template: '<a data-link><slot /></a>',
        },
        InsuranceAgentTab: { template: '<div data-aba-antiga />' },
        CotacaoNaPagina: {
          props: ['titulo', 'podeGerenciar'],
          template:
            '<section data-como-atende>{{ titulo }} {{ podeGerenciar }}</section>',
        },
        GavetaDaCotacao: true,
      },
    },
  });
  await flushPromises();
  return wrapper;
};

describe('Agente de Cotação no desenho novo', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    permissoes.insurance_manage = true;
    permissoes.autonomia_manage = true;
    api.getQuoteAgent.mockResolvedValue({ data: { payload: cotando } });
    api.getMeasurement.mockResolvedValue({ data: { payload: { quotes: 42 } } });
  });

  it('cotando: o topo diz em quantos produtos, onde atende e o selo verde', async () => {
    const wrapper = await montar();

    expect(wrapper.get('[data-titulo-da-tela]').text()).toBe(
      'INSURANCE.AGENTE_NOVO.TOPO.COTANDO'
    );
    expect(wrapper.get('[data-topo-apoio]').text()).toContain(
      'Corretora Exemplo'
    );
    expect(wrapper.find('[data-topo-canal]').exists()).toBe(true);
    expect(wrapper.find('[data-selo-cotando]').exists()).toBe(true);
  });

  it('cotando: o corpo mostra onde atende, as cotações, os produtos e como atende', async () => {
    const wrapper = await montar();

    expect(wrapper.get('[data-onde-atende]').text()).toContain(
      'WhatsApp Vendas'
    );
    expect(wrapper.get('[data-cotacoes]').text()).toContain(
      'INSURANCE.AGENTE_NOVO.INDO.COTACOES'
    );
    const produtos = wrapper.findAll('[data-o-que-cota] li');
    expect(produtos.map(p => p.text())).toEqual(['Automóvel', 'Residencial']);
    expect(wrapper.get('[data-como-atende]').text()).toContain(
      'INSURANCE.AGENTE_NOVO.ATENDE.TITULO'
    );
    expect(wrapper.find('[data-aba-antiga]').exists()).toBe(false);
  });

  it('sem cotação nos 30 dias, diz que nenhuma; sem leitura da medida, diz que não deu e não zera', async () => {
    api.getMeasurement.mockResolvedValueOnce({
      data: { payload: { quotes: 0 } },
    });
    let wrapper = await montar();
    expect(wrapper.get('[data-cotacoes]').text()).toContain(
      'INSURANCE.AGENTE_NOVO.INDO.NENHUMA'
    );
    wrapper.unmount();

    api.getMeasurement.mockRejectedValueOnce(new Error('rede'));
    wrapper = await montar();
    expect(wrapper.get('[data-cotacoes]').text()).toContain(
      'INSURANCE.AGENTE_NOVO.INDO.SEM_LEITURA'
    );
    expect(wrapper.get('[data-cotacoes]').text()).not.toContain('NENHUMA');
  });

  it('mudar onde atende e abrir a página levam à página do agente', async () => {
    const wrapper = await montar();

    await wrapper.get('[data-mudar-onde-atende]').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'autonomia_agent_panel',
      params: { agentId: 9, tab: 'channels' },
    });
    await wrapper.get('[data-abrir-pagina]').trigger('click');
    expect(push).toHaveBeenLastCalledWith({
      name: 'autonomia_agent_panel',
      params: { agentId: 9 },
    });
  });

  it('sem a permissão de agentes, não oferece mudar o canal nem abrir a página; sem a de cotação, não altera', async () => {
    permissoes.autonomia_manage = false;
    permissoes.insurance_manage = false;
    const wrapper = await montar();

    expect(wrapper.find('[data-mudar-onde-atende]').exists()).toBe(false);
    expect(wrapper.find('[data-rodape-do-agente]').exists()).toBe(false);
    expect(wrapper.get('[data-como-atende]').text()).toContain('false');
  });

  it.each([
    ['sem agente', null],
    ['pausado', { ...cotando, enabled: false, status: 'paused' }],
    ['sem canal', { ...cotando, tem_onde_trabalhar: false }],
    ['sem produto', { ...cotando, specialists: [] }],
  ])(
    '%s: até os próximos PRs, a aba antiga mostra o caso dentro da moldura nova',
    async (_caso, payload) => {
      api.getQuoteAgent.mockResolvedValue({ data: { payload } });
      const wrapper = await montar();

      expect(wrapper.find('[data-aba-antiga]').exists()).toBe(true);
      expect(wrapper.find('[data-selo-cotando]').exists()).toBe(false);
      expect(wrapper.get('[data-titulo-da-tela]').text()).toBe(
        'INSURANCE.AGENTE_NOVO.TOPO.TITULO'
      );
    }
  );

  it('a leitura falhou: o topo diz que não abriu, que nada mudou, e abre de novo; na segunda falha, oferece o suporte', async () => {
    api.getQuoteAgent.mockRejectedValue(new Error('rede'));
    const wrapper = await montar();

    expect(wrapper.get('[data-titulo-da-tela]').text()).toBe(
      'INSURANCE.AGENTE_NOVO.TOPO.NAO_ABRIU'
    );
    expect(wrapper.find('[data-nao-abriu]').exists()).toBe(true);
    expect(wrapper.find('[data-pedir-ajuda]').exists()).toBe(false);
    expect(wrapper.find('[data-aba-antiga]').exists()).toBe(false);

    await wrapper.get('[data-abrir-de-novo]').trigger('click');
    await flushPromises();
    expect(api.getQuoteAgent).toHaveBeenCalledTimes(2);
    expect(wrapper.find('[data-pedir-ajuda]').exists()).toBe(true);

    api.getQuoteAgent.mockResolvedValue({ data: { payload: cotando } });
    await wrapper.get('[data-abrir-de-novo]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-nao-abriu]').exists()).toBe(false);
    expect(wrapper.find('[data-selo-cotando]').exists()).toBe(true);
  });

  it('sem os canais no payload (antes do A1), não inventa o nome: diz que atende num canal da conta', async () => {
    api.getQuoteAgent.mockResolvedValue({
      data: { payload: { ...cotando, channels: undefined } },
    });
    const wrapper = await montar();

    expect(wrapper.find('[data-topo-canal]').exists()).toBe(false);
    expect(wrapper.get('[data-onde-atende]').text()).toContain(
      'INSURANCE.AGENTE_NOVO.INDO.NUM_CANAL'
    );
  });
});
