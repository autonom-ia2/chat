/* eslint-disable vue/one-component-per-file -- a página e os stubs do teste vivem aqui */
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { defineComponent, h, onMounted } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import TopoDoAgente from './TopoDoAgente.vue';
import CorpoDoAgente from './CorpoDoAgente.vue';
import { useAgenteDaCotacao } from './useAgenteDaCotacao';

// #3704 PR 1 — o topo e o corpo da aba Agente de Cotação no desenho novo. Os dois leem o mesmo agente
// (useAgenteDaCotacao): aqui sobem juntos, como na página.
const api = vi.hoisted(() => ({
  getQuoteAgent: vi.fn(),
  getMeasurement: vi.fn(),
  getConnection: vi.fn(),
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
  return {
    useMapGetter: () => computed(() => false),
    useStore: () => ({ dispatch: () => Promise.resolve() }),
  };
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

// Como a casca: ela lê o agente uma vez, e o topo e o corpo mostram.
const Pagina = defineComponent({
  setup: () => {
    const { carregar } = useAgenteDaCotacao();
    onMounted(carregar);
    return () => h('div', [h(TopoDoAgente), h(CorpoDoAgente)]);
  },
});

const AbaAntiga = defineComponent({
  template: '<div data-aba-antiga />',
});
const Gaveta = defineComponent({
  template: '<div data-gaveta />',
});

const montar = async () => {
  const wrapper = mount(Pagina, {
    global: {
      stubs: {
        RouterLink: {
          props: ['to'],
          template: '<a data-link><slot /></a>',
        },
        InsuranceAgentTab: AbaAntiga,
        CotacaoNaPagina: {
          props: ['titulo', 'podeGerenciar'],
          emits: ['alterar'],
          template:
            "<section data-como-atende @click=\"$emit('alterar', 'perguntas')\">{{ titulo }} {{ podeGerenciar }}</section>",
        },
        GavetaDaCotacao: Gaveta,
        OndeAtendeNaCotacao: {
          props: ['modo'],
          template: '<div data-onde-atende-na-cotacao :data-modo="modo" />',
        },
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
    api.getConnection.mockResolvedValue({
      data: { payload: { status: 'ready' } },
    });
  });

  it('cotando: o topo diz em quantos produtos, a corretora e o selo verde (onde atende fica no quadro de baixo)', async () => {
    const wrapper = await montar();

    expect(wrapper.get('[data-titulo-da-tela]').text()).toBe(
      'INSURANCE.AGENTE_NOVO.TOPO.COTANDO'
    );
    expect(wrapper.get('[data-topo-apoio]').text()).toContain(
      'Corretora Exemplo'
    );
    expect(wrapper.get('[data-topo-apoio]').text()).not.toContain(
      'WhatsApp Vendas'
    );
    expect(wrapper.get('[data-topo-selo]').attributes('data-tom')).toBe('ok');
    expect(wrapper.get('[data-logo-aggilizador]').attributes('alt')).toBe('');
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
    expect(wrapper.get('[data-outros-produtos]').text()).toBe(
      'INSURANCE.AGENTE_NOVO.COTA.OUTROS'
    );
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

  it('mudar onde atende abre a gaveta "Onde e quando" aqui mesmo; abrir a página leva à página do agente', async () => {
    const wrapper = await montar();

    await wrapper.get('[data-mudar-onde-atende]').trigger('click');
    expect(push).not.toHaveBeenCalled();
    expect(
      wrapper.get('[data-onde-atende-na-cotacao]').attributes('data-modo')
    ).toBe('alterar');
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

  it.each([['sem agente', null]])(
    '%s: até o PR 2, a aba antiga mostra o caso dentro da moldura nova',
    async (_caso, payload) => {
      api.getQuoteAgent.mockResolvedValue({ data: { payload } });
      const wrapper = await montar();

      expect(wrapper.find('[data-aba-antiga]').exists()).toBe(true);
      expect(wrapper.find('[data-topo-selo]').exists()).toBe(false);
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

    // Tentando de novo: o problema continua na tela, com o botão girando, até a resposta chegar.
    let responder;
    api.getQuoteAgent.mockReturnValue(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    await wrapper.get('[data-abrir-de-novo]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-nao-abriu]').exists()).toBe(true);
    expect(wrapper.get('[data-abrir-de-novo]').attributes('aria-busy')).toBe(
      'true'
    );

    responder({ data: { payload: cotando } });
    await flushPromises();
    expect(wrapper.find('[data-nao-abriu]').exists()).toBe(false);
    expect(wrapper.find('[data-topo-selo]').exists()).toBe(true);
  });

  it('sem os canais no payload (antes do A1), não inventa o nome: diz que atende num canal da conta', async () => {
    api.getQuoteAgent.mockResolvedValue({
      data: { payload: { ...cotando, channels: undefined } },
    });
    const wrapper = await montar();

    expect(wrapper.get('[data-topo-apoio]').text()).not.toContain('ATENDE_EM');
    expect(wrapper.get('[data-onde-atende]').text()).toContain(
      'INSURANCE.AGENTE_NOVO.INDO.NUM_CANAL'
    );
  });

  it.each([
    [
      'a senha foi recusada',
      { data: { payload: { status: 'auth_required' } } },
    ],
    ['sem conexão', { data: { payload: null } }],
  ])(
    '%s: não diz que está cotando nem mostra o selo verde',
    async (_caso, resposta) => {
      api.getConnection.mockResolvedValue(resposta);
      const wrapper = await montar();

      expect(wrapper.get('[data-topo-selo]').attributes('data-tom')).not.toBe(
        'ok'
      );
      expect(wrapper.find('[data-corpo-cotando]').exists()).toBe(false);
    }
  );

  it('a conexão não leu: não declara que está cotando', async () => {
    api.getConnection.mockRejectedValue(new Error('rede'));
    const wrapper = await montar();

    expect(wrapper.get('[data-topo-selo]').attributes('data-tom')).not.toBe(
      'ok'
    );
    expect(wrapper.find('[data-corpo-cotando]').exists()).toBe(false);
  });

  it('a medida demora: a tela abre e só o número espera', async () => {
    api.getMeasurement.mockReturnValue(new Promise(() => {}));
    const wrapper = await montar();

    expect(wrapper.find('[data-corpo-cotando]').exists()).toBe(true);
    expect(wrapper.find('[data-cotacoes-carregando]').exists()).toBe(true);
  });

  it('a medida sem o número não vira "nenhuma cotação"', async () => {
    api.getMeasurement.mockResolvedValue({ data: { payload: {} } });
    const wrapper = await montar();

    expect(wrapper.get('[data-cotacoes]').text()).toContain(
      'INSURANCE.AGENTE_NOVO.INDO.SEM_LEITURA'
    );
  });

  it('a aba antiga criou ou mudou o agente: o topo passa a mostrar o novo', async () => {
    api.getQuoteAgent.mockResolvedValue({ data: { payload: null } });
    const wrapper = await montar();
    expect(wrapper.text()).not.toContain('Corretora Exemplo');

    const aba = wrapper.findComponent(AbaAntiga);
    aba.vm.$emit('mudou', { ...cotando, enabled: false, status: 'draft' });
    await flushPromises();

    expect(wrapper.get('[data-topo-apoio]').text()).toContain(
      'Corretora Exemplo'
    );
    expect(wrapper.get('[data-topo-selo]').text()).toBe(
      'INSURANCE.AGENTE_NOVO.PROBLEMA.SELO.PAUSA'
    );
  });

  it('a gaveta só releu depois de uma recusa: ao fechar, não diz que salvou', async () => {
    const wrapper = await montar();
    await wrapper.get('[data-como-atende]').trigger('click');
    const gaveta = wrapper.findComponent(Gaveta);

    gaveta.vm.$emit('atualizado', cotando, { relido: true });
    gaveta.vm.$emit('fechar');
    await flushPromises();
    expect(useAlert).not.toHaveBeenCalled();

    await wrapper.get('[data-como-atende]').trigger('click');
    const outra = wrapper.findComponent(Gaveta);
    outra.vm.$emit('atualizado', cotando);
    outra.vm.$emit('fechar');
    await flushPromises();
    expect(useAlert).toHaveBeenCalledWith('INSURANCE.AGENTE_NOVO.SALVO');
  });
});
